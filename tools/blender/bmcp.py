"""Talk to the Blender MCP add-on running inside the user's open Blender (127.0.0.1:9876).
This is the same JSON protocol the blender-mcp server uses, so it drives the live Blender window.

  python tools/blender/bmcp.py ping
  python tools/blender/bmcp.py exec SCRIPT.py            # run a Python file inside Blender (bpy available)
  python tools/blender/bmcp.py code "print(bpy.data.objects.keys())"
  python tools/blender/bmcp.py info                      # scene info
  python tools/blender/bmcp.py shot OUT.png [max_size]   # viewport screenshot to a file
"""
import json, socket, sys, os

HOST, PORT = "127.0.0.1", 9876


def call(cmd_type, params=None, timeout=1800):
    s = socket.create_connection((HOST, PORT), timeout=timeout)
    s.sendall(json.dumps({"type": cmd_type, "params": params or {}}).encode("utf-8"))
    buf = b""
    while True:
        chunk = s.recv(1 << 20)
        if not chunk:
            break
        buf += chunk
        try:
            res = json.loads(buf.decode("utf-8"))
            s.close()
            return res
        except ValueError:
            continue
    s.close()
    return json.loads(buf.decode("utf-8")) if buf else {"status": "error", "message": "no reply"}


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 1
    op = sys.argv[1]
    if op == "ping":
        res = call("ping")
    elif op == "info":
        res = call("get_scene_info")
    elif op == "exec":
        code = open(sys.argv[2], encoding="utf-8").read()
        res = call("execute_code", {"code": code})
    elif op == "code":
        res = call("execute_code", {"code": sys.argv[2]})
    elif op == "shot":
        out = os.path.abspath(sys.argv[2])
        size = int(sys.argv[3]) if len(sys.argv) > 3 else 1000
        res = call("get_viewport_screenshot", {"max_size": size, "filepath": out, "format": "png"})
    else:
        print("unknown op", op)
        return 1
    print(json.dumps(res, ensure_ascii=False, indent=1)[:20000])
    return 0 if res.get("status") == "success" else 2


if __name__ == "__main__":
    sys.exit(main())
