import json
from urllib.parse import urlencode
from urllib.request import Request, urlopen


def test_query_authenticated_stream_crosses_origins(servers):
    with servers() as token:
        origin="http://127.0.0.1"
        url=origin+":60002/api/v1/events?"+urlencode({"token":token})
        with urlopen(url,timeout=4) as stream:
            assert stream.headers["content-type"].startswith("text/event-stream")
            def event():
                lines=[]
                while line:=stream.readline().strip():
                    lines.append(line.decode())
                return lines
            assert "event: ping" in event()
            request=Request(origin+":60001/api/v1/notes/Cross.md",method="PUT",data=b'{"content":"shared"}',
                            headers={"Authorization":"Bearer "+token,"Content-Type":"application/json"})
            with urlopen(request,timeout=4) as reply:
                assert json.load(reply)["filename"]=="Cross.md"
            assert "event: notes_changed" in event()
