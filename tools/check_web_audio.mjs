// Exercise the audio adapter in a locally packaged Godot 4.7.2 Web build.
// Usage: node tools/check_web_audio.mjs path/to/HEMOWORKS-Web/index.js
import { strict as assert } from "node:assert";
import { readFileSync } from "node:fs";
import { runInNewContext } from "node:vm";

const loader = readFileSync(process.argv[2], "utf8");
const first = loader.indexOf("var GodotAudio=");
const last = loader.indexOf("};function _godot_audio", first);
assert(first >= 0 && last > first, "Review the exported audio adapter after updating Godot");
const audio = runInNewContext(loader.slice(first, last + 2) + "GodotAudio", {}, {timeout: 1000});

class Gain {
    constructor() {
        this.gain = {value: 1};
        this.outputs = new Set();
    }
    connect(node) { this.outputs.add(node); return node; }
    disconnect() { this.outputs.clear(); }
}
audio.ctx = {destination: {}, createGain: () => new Gain()};
audio.buses = [];
audio.set_sample_bus_count(1);
const master = audio.Bus.getBus(0);
// Match _ensure_buses() in scripts/core/audio.gd. -1 appends a bus.
for (let index = 1; index <= 3; index++) {
    audio.add_sample_bus(-1);
    audio.set_sample_bus_send(index, 0);
    assert.equal(audio.Bus.getBus(0), master, "Adding a bus must not move Master");
    assert(master.getOutputNode().outputs.has(audio.ctx.destination), "Master disconnected");
    const bus = audio.Bus.getBus(index);
    assert(bus.getOutputNode().outputs.has(master.getInputNode()), "Bus disconnected");
}
for (const [mode, begin, loop] of [["forward", 0, true], ["disabled", 0, false], ["forward", 30, false]]) {
    const node = Object.create(audio.SampleNode.prototype);
    node.getSample = () => ({loopMode: mode, loopBegin: begin});
    node.offset = .6;
    node._source = {loop: false, buffer: {duration: 1.5}, addEventListener() {}};
    node._addEndedListener();
    assert.equal(node._source.loop, loop, "Use a native loop for a full forward clip");
    node._playbackPosition = 3.6;
    assert(Math.abs(node.getPlaybackPosition() - (loop ? .6 : 3.6)) < 1e-6);
}
console.log("Web Audio OK · Master, Music, SFX and UI routing, forward loops and seek offsets");
