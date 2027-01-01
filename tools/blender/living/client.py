"""Example command line MCP client. Supply a tool name and a JSON object."""
import asyncio
import datetime
import json
import os
from pathlib import Path
import sys
from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client


async def call(jobs, verify=None):
    server = StdioServerParameters(command=sys.executable,
        args=["-B", str(Path(__file__).with_name("server.py"))], env=dict(os.environ))
    async with stdio_client(server) as (read, write):
        async with ClientSession(read, write) as session:
            init = await session.initialize()
            tools = [t.name for t in (await session.list_tools()).tools]
            print(json.dumps(dict(server=init.serverInfo.name, protocol=init.protocolVersion,
                                  tools=tools)), flush=True)
            for name, params in jobs:
                if name not in tools:
                    raise ValueError(name)
                result = await session.call_tool(name, params,
                    read_timeout_seconds=datetime.timedelta(hours=3))
                if result.isError:
                    print(result.content[0].text, file=sys.stderr)
                    return 1
                data = result.structuredContent or json.loads(result.content[0].text)
                print(json.dumps(dict(tool=name, result=data), ensure_ascii=False), flush=True)
                if verify is not None:
                    verify(name, params, data)
    return 0


if __name__ == "__main__":
    if len(sys.argv) <= 1:
        jobs = [("scene_info", {})]
    elif sys.argv[1] == "--jobs":
        jobs = json.loads(sys.argv[2])
    else:
        jobs = [(sys.argv[1], json.loads(sys.argv[2]) if len(sys.argv) > 2 else {})]
    sys.exit(asyncio.run(call(jobs)))
