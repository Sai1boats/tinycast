import json

from fastapi import HTTPException

from .files import packed

EARLIEST = "0001-01-01T00:00:00.000000Z"


def rank(item):
    return item.get("updatedAt", EARLIEST), json.dumps(item, ensure_ascii=False, sort_keys=True)


def merge(current, edit, stamp):
    revision = current["revision"]
    if edit.base_revision is not None and edit.base_revision > revision:
        raise HTTPException(409, "base_revision is ahead of server")
    stale = edit.base_revision is not None and edit.base_revision < revision
    old = {item["id"]: item for item in current["items"]}
    rows = []
    for item in edit.items:
        row = item.record()
        before = old.get(row["id"])
        if before:
            for field in ("plannedDay", "sourceNote"):
                if field not in item.model_fields_set and field in before:
                    row[field] = before[field]
        rows.append(row)
    incoming = {item["id"]: item for item in rows}
    deleted = set(current["deleted_ids"]) | {str(key).upper() for key in edit.deleted_ids}
    if not stale:
        deleted.update(old.keys() - incoming.keys())
    winners = dict(old) if stale else {}
    for key, row in incoming.items():
        before = old.get(key)
        if "updatedAt" not in row:
            same = before and {k: v for k, v in before.items() if k != "updatedAt"} == row
            row["updatedAt"] = before["updatedAt"] if same else EARLIEST if stale and before else stamp
        winners[key] = max((before, row), key=rank) if stale and before else row

    projects = sorted(set(current["projects"]) | set(edit.projects)) if stale else edit.projects
    colors = current["projectColors"].copy()
    for name, color in (edit.projectColors or {}).items():
        colors[name] = max(colors.get(name, ""), color) if stale else color
    # A concurrent child of a deleted parent follows the deletion.
    deleted.update(key for key, row in winners.items() if row.get("parentID") in deleted)
    items = {key: dict(row) for key, row in winners.items() if key not in deleted}
    roots = {key for key, row in items.items() if not row.get("parentID")}
    for row in items.values():
        parent = row.get("parentID")
        if parent is None:
            continue
        if parent not in roots:
            row.pop("parentID")
            continue
        if "project" in items[parent]:
            row["project"] = items[parent]["project"]
        else:
            row.pop("project", None)
        if items[parent]["isCompleted"]:
            row["isCompleted"] = True
    return dict(projects=projects, projectColors={k: v for k, v in colors.items() if k in projects},
                items=[items[k] for k in sorted(items)] if stale else list(items.values()),
                revision=revision + 1, updated_at=stamp, updated_by=edit.updated_by or "",
                deleted_ids=sorted(deleted))


def write_board(db, state):
    board = {k: state[k] for k in ("projects", "projectColors", "items")}
    db.execute("INSERT OR REPLACE INTO todos_state VALUES(1,?,?,?,?,?)",
               (state["revision"], state["updated_at"], state["updated_by"], packed(board), packed(state["deleted_ids"])))
    db.execute("INSERT INTO file_ops(op,name,content) VALUES('board','todos.json',?)", (packed(board).encode(),))


def read_board(db):
    row = db.execute("SELECT * FROM todos_state WHERE id=1").fetchone()
    return dict(**json.loads(row["board_json"]), revision=row["revision"], updated_at=row["updated_at"],
                updated_by=row["updated_by"], deleted_ids=json.loads(row["deleted_ids_json"]))
