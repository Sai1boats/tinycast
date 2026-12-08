import json
import shutil
import subprocess
from pathlib import Path
from uuid import UUID

import pytest

from conftest import ROOT


@pytest.mark.skipif(not shutil.which("swiftc"),reason="native Swift compiler unavailable")
def test_shipped_native_decoder_and_encoder(client,tmp_path):
    native=ROOT.parent/"Tinycast/Features/Todos/Model/LocalTodo.swift"
    source=tmp_path/"main.swift"
    source.write_text("""
import Foundation
let bytes = FileHandle.standardInput.readDataToEndOfFile()
let board = try JSONDecoder().decode(TodoBoard.self, from: bytes).validated()
FileHandle.standardOutput.write(try JSONEncoder().encode(board))
""")
    binary=tmp_path/"check"
    subprocess.run(["swiftc",str(native),str(source),"-o",str(binary)],check=True,capture_output=True)
    item=dict(id=str(UUID(int=1)).upper(),title="native",isCompleted=False,project="P",reminder=12345678.25,
              notes="note",priority="medium",estimatedPomodoros=4,completedPomodoros=1,focusedMinutes=25)
    body=dict(projects=["P"],projectColors={"P":"#A78BFA"},items=[item])
    response=client.put("/api/v1/todos",json={**body,"base_revision":0})
    assert response.status_code==200
    out=subprocess.run([binary],input=response.content,capture_output=True,check=True)
    assert json.loads(out.stdout)==body
    assert client.put("/api/v1/todos",json=json.loads(out.stdout)).status_code==200
