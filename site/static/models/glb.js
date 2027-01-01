// The portable Blender export has a pair of linearly animated morphs per
// surface and an optional rigid drive. This reader is specific to those files.
(function (root) {
  "use strict";
  const vertex = `#version 300 es
precision highp float;
layout(location=0) in vec3 position;
layout(location=1) in vec3 normal;
layout(location=2) in vec4 pigment;
layout(location=3) in vec3 shapeA;
layout(location=4) in vec3 shapeB;
layout(location=5) in vec3 deltaA;
layout(location=6) in vec3 deltaB;
uniform vec2 weights;
uniform vec4 turn;
uniform vec4 drive;
uniform vec3 origin;
uniform float zoom;
uniform vec2 framing;
out vec3 N;
out vec3 dye;
vec3 spin(vec4 q, vec3 v) {
    return v+2.0*cross(q.xyz,cross(q.xyz,v)+q.w*v);
}
void main() {
    vec3 p = position + shapeA*weights.x + shapeB*weights.y;
    vec3 n = normal + deltaA*weights.x + deltaB*weights.y;
    N = spin(turn,spin(drive,n));
    dye = pigment.rgb;
    p = spin(turn,spin(drive,p)+origin);
    gl_Position = vec4(p.xy * (.744*zoom) + framing, -p.z*.35, 1.);
}`;
  const fragment = `#version 300 es
precision highp float;
in vec3 N;
in vec3 dye;
uniform vec3 emission;
uniform vec2 finish;
uniform bool shell;
out vec4 outColor;
float lobe(vec3 n,vec3 axis,float sharpness,float stretch) {
    vec3 d=normalize(axis);
    vec3 u=normalize(cross(d,vec3(0.,1.,0.)));
    vec3 v=cross(d,u);
    vec2 h=vec2(dot(n,u),dot(n,v)*stretch);
    return exp(-dot(h,h)*sharpness)*smoothstep(.25,.9,dot(n,d));
}
void main() {
    vec3 n=normalize(N);
    float rim=pow(1.-clamp(n.z,0.,1.),2.85);
    if(shell) {
        float a=.052+.52*rim;
        outColor=vec4(mix(vec3(.18,.41,.64),vec3(.54,.90,1.),rim)*a,a);
        return;
    }
    float key=max(dot(n,normalize(vec3(-.65,.78,1.))),0.);
    float fill=max(dot(n,normalize(vec3(.62,-.5,.5))),0.);
    vec3 c=dye*(vec3(.31,.28,.4)+key*vec3(.91,.85,.8)+fill*vec3(.45,.37,.49));
    c+=emission*.68;
    float sharpness=21.+finish.x*82.;
    vec3 refl=vec3(1.,.94,.8)*(lobe(n,vec3(-.43,.45,1.),sharpness,1.8)*.70+
                                 lobe(n,vec3(-.43,.45,1.),11.,1.5)*.11);
    refl+=vec3(.38,.87,1.)*lobe(n,vec3(.83,.78,.8),sharpness*.43,.56)*.58;
    refl+=vec3(1.,.44,.53)*lobe(n,vec3(-.2,-1.,.58),sharpness*.44,1.8)*.53;
    refl+=vec3(.87,.75,1.)*lobe(n,vec3(.69,-.61,1.),sharpness*1.24,2.1)*.34;
    c+=refl*(.25+.88*finish.x+finish.y*.29);
    c+=(vec3(.26,.26,.56)+dye*.63)*rim;
    c=mix(c,.76+.24*(1.-exp(-max(c-.76,vec3(0.))/.24)),step(.76,c));
    outColor=vec4(pow(max(c,vec3(0.)),vec3(1./2.2)),1.);
}`;

  function parse(bytes) {
    const file = new DataView(bytes);
    if (file.getUint32(0,true)!==0x46546c67 || file.getUint32(4,true)!==2 ||
        file.getUint32(8,true)!==bytes.byteLength || file.getUint32(16,true)!==0x4e4f534a) throw Error("Invalid GLB");
    const length=file.getUint32(12,true), offset=length+28;
    const doc=JSON.parse(new TextDecoder().decode(new Uint8Array(bytes,20,length)));
    if (file.getUint32(offset-4,true)!==0x004e4942 || doc.asset.generator!=="HEMOWORKS • Blender MCP" ||
        doc.buffers[0].byteLength+offset!==bytes.byteLength) throw Error("Unexpected model data");
    function data(id) {
      const a=doc.accessors[id], b=doc.bufferViews[a.bufferView];
      const width={SCALAR:1,VEC3:3,VEC4:4}[a.type];
      const Type={5121:Uint8Array,5123:Uint16Array,5125:Uint32Array,5126:Float32Array}[a.componentType];
      if (!Type || a.count*width*Type.BYTES_PER_ELEMENT!==b.byteLength || b.byteStride) throw Error("Unexpected accessor");
      return { values:new Type(bytes,offset+b.byteOffset,a.count*width), width, type:a.componentType, normalized:!!a.normalized };
    }
    const parts=[];
    for (const [nodeID,n] of doc.nodes.entries()) {
      for (const p of doc.meshes[n.mesh].primitives) {
        const mat=doc.materials[p.material], finish=mat.pbrMetallicRoughness, a=p.attributes;
        const attrs=[a.POSITION,a.NORMAL,a.COLOR_0];
        if (p.targets) attrs.push(p.targets[0].POSITION,p.targets[1].POSITION,p.targets[0].NORMAL,p.targets[1].NORMAL);
        parts.push({node:nodeID,study:mat.name.endsWith("_study"), attrs:attrs.map(data), indices:data(p.indices), origin:n.translation||[0,0,0],
          metal:finish.metallicFactor, gloss:Math.max(.15,Math.min(1,1.28-2*finish.roughnessFactor)), emission:mat.emissiveFactor});
      }
    }
    const anim=doc.animations[0], curves=anim.samplers.map(s=>data(s.output).values);
    const times=data(anim.samplers[0].input).values;
    const frames=times.length-1, duration=times[frames];
    if (!frames || curves[0].length!==2*times.length || !Number.isFinite(duration) || duration<=0) throw Error("Invalid action");
    const pose=(t)=>{
      const f=Math.max(0,Math.min(1,t))*frames, k=Math.min(frames-1,Math.floor(f)), a=f-k;
      const lerp=(track,index,w)=>track[k*w+index]*(1-a)+track[(k+1)*w+index]*a;
      const q=curves[1] ? unit([0,1,2,3].map(i=>lerp(curves[1],i,4))) : identity;
      return {weights:[lerp(curves[0],0,2),lerp(curves[0],1,2)],drive:q};
    };
    return {name:doc.scenes[0].name, parts, duration, frames, pose};
  }

  const identity=[0,0,0,1];
  function unit(q) {
    const d=Math.hypot(...q)||1;
    return q.map(i=>i/d);
  }
  function multiply([a,b,c,d],[x,y,z,w]) {
    return unit([d*x+a*w+b*z-c*y,d*y-a*z+b*w+c*x,d*z+a*y-b*x+c*w,d*w-a*x-b*y-c*z]);
  }
  function axis(i,t) {
    const q=[0,0,0,Math.cos(t/2)];
    q[i]=Math.sin(t/2);
    return q;
  }
  function orbit(q,dx,dy) {
    return multiply(axis(1,dx),multiply(axis(0,dy),q));
  }
  function upright(enemy=false) {
    return orbit(axis(0,Math.PI/2),enemy?-.46:-.31,enemy?-.66:-.44);
  }

  function renderer(canvas) {
    const gl=canvas.getContext("webgl2",{alpha:true,antialias:true,premultipliedAlpha:true,powerPreference:"low-power"});
    if (!gl) throw Error("WebGL 2 unavailable");
    function compile(code,type) {
      const sh=gl.createShader(type);
      gl.shaderSource(sh,code);
      gl.compileShader(sh);
      if (!gl.getShaderParameter(sh,gl.COMPILE_STATUS)) throw Error(gl.getShaderInfoLog(sh));
      return sh;
    }
    const program=gl.createProgram();
    const vs=compile(vertex,gl.VERTEX_SHADER), fs=compile(fragment,gl.FRAGMENT_SHADER);
    gl.attachShader(program,vs);
    gl.attachShader(program,fs);
    gl.linkProgram(program);
    gl.deleteShader(vs);
    gl.deleteShader(fs);
    if (!gl.getProgramParameter(program,gl.LINK_STATUS)) throw Error(gl.getProgramInfoLog(program));
    const u={};
    for (const key of ["weights","turn","drive","origin","zoom","framing","emission","finish","shell"]) u[key]=gl.getUniformLocation(program,key);
    gl.useProgram(program);
    gl.enable(gl.DEPTH_TEST);
    gl.enable(gl.CULL_FACE);
    gl.clearColor(0,0,0,0);
    const buffers=[], parts=[];
    let sample=null;
    function clear() {
      for (const part of parts) gl.deleteVertexArray(part.vao);
      for (const b of buffers) gl.deleteBuffer(b);
      buffers.length=parts.length=0;
      sample=null;
    }
    function upload(type,values) {
      const b=gl.createBuffer();
      buffers.push(b);
      gl.bindBuffer(type,b);
      gl.bufferData(type,values,gl.STATIC_DRAW);
    }
    function load(model) {
      clear();
      sample=model.pose;
      for (const p of model.parts) {
        const vao=gl.createVertexArray();
        gl.bindVertexArray(vao);
        p.attrs.forEach((v,i)=>{
          upload(gl.ARRAY_BUFFER,v.values);
          gl.enableVertexAttribArray(i);
          gl.vertexAttribPointer(i,v.width,v.type,v.normalized,0,0);
        });
        upload(gl.ELEMENT_ARRAY_BUFFER,p.indices.values);
        parts.push({vao,study:p.study,count:p.indices.values.length,type:p.indices.type,origin:p.origin,node:p.node,
                   emission:p.emission, gloss:p.gloss, metal:p.metal});
      }
      gl.bindVertexArray(null);
      gl.bindBuffer(gl.ARRAY_BUFFER,null);
    }
    function draw(time,q,scale,isolate=false,offset=[0,0]) {
      if (!sample) return;
      const {weights,drive}=sample(time);
      gl.viewport(0,0,canvas.width,canvas.height);
      gl.clear(gl.COLOR_BUFFER_BIT|gl.DEPTH_BUFFER_BIT);
      gl.uniform1f(u.zoom,scale);
      gl.uniform2fv(u.framing,offset);
      gl.uniform4fv(u.turn,q);
      gl.uniform2fv(u.weights,weights);
      // Draw the inspected structures to depth first. The shell can be
      // ghosted over them, including the back view of the capillaries.
      const surface=p=>{
        gl.uniform3fv(u.origin,p.origin);
        gl.uniform4fv(u.drive,p.node===0?identity:drive);
        gl.uniform3fv(u.emission,p.emission);
        gl.uniform2f(u.finish,p.gloss,p.metal);
        gl.bindVertexArray(p.vao);
        gl.drawElements(gl.TRIANGLES,p.count,p.type,0);
      };
      gl.uniform1i(u.shell,0);
      for (const p of parts) if (!isolate || p.study) surface(p);
      if (isolate) {
        gl.uniform1i(u.shell,1);
        gl.enable(gl.BLEND);
        gl.blendFunc(gl.ONE,gl.ONE_MINUS_SRC_ALPHA);
        gl.depthMask(false);
        for (const p of parts) if (!p.study) surface(p);
        gl.depthMask(true);
        gl.disable(gl.BLEND);
      }
      gl.bindVertexArray(null);
    }
    return {clear,load,draw};
  }
  root.HemoGL={parse,renderer,axis,orbit,upright,vertex,fragment};
})(globalThis);
