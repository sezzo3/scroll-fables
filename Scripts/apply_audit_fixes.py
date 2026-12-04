#!/usr/bin/env python3
"""Apply the historical catalogue edits with a verified, atomic write."""
import argparse
from datetime import datetime, timezone
import fcntl
import json
import os
from pathlib import Path
import stat
import tempfile


def load_catalogue(raw):
    def unique_object(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                raise ValueError(f"Duplicate JSON key: {key}")
            result[key] = value
        return result

    return json.loads(raw, object_pairs_hook=unique_object)


def catalogue_ids(data):
    if not isinstance(data, dict) or not isinstance(data.get("fables"), list) or not data["fables"]:
        raise ValueError("Expected a non-empty fables array")
    ids = []
    for fable in data["fables"]:
        if not isinstance(fable, dict) or not isinstance(fable.get("id"), str) or not fable["id"].strip():
            raise ValueError("Expected a non-empty fable ID")
        body = fable.get("body")
        if not isinstance(body, list) or not body or any(not isinstance(p, str) or not p.strip() for p in body):
            raise ValueError(f"Invalid body for {fable['id']}")
        ids.append(fable["id"])
    if len(ids) != len(set(ids)):
        raise ValueError("Duplicate fable IDs")
    return ids


def write_catalogue(path, original, data):
    rendered = (json.dumps(data, indent=2, ensure_ascii=False, allow_nan=False) + "\n").encode("utf-8")
    if catalogue_ids(load_catalogue(original)) != catalogue_ids(load_catalogue(rendered)):
        raise ValueError("Fable IDs or ordering changed")
    mode = path.lstat().st_mode
    if not stat.S_ISREG(mode):
        raise ValueError("Catalogue must be a regular file")
    if path.read_bytes() != original:
        raise RuntimeError("Catalogue changed since it was read")

    stamp = datetime.now(timezone.utc).strftime("%Y%m%d_%H%M%S_%fZ")
    with tempfile.NamedTemporaryFile(dir=path.parent, prefix=f"{path.name}.bak.{stamp}.", delete=False) as backup:
        backup_path = Path(backup.name)
        try:
            backup.write(original)
            backup.flush()
            os.fsync(backup.fileno())
        except BaseException:
            backup_path.unlink(missing_ok=True)
            raise

    with tempfile.NamedTemporaryFile(dir=path.parent, prefix=f".{path.name}.", delete=False) as pending:
        pending_path = Path(pending.name)
        try:
            with pending:
                pending.write(rendered)
                pending.flush()
                os.fchmod(pending.fileno(), stat.S_IMODE(mode))
                os.fsync(pending.fileno())
            if path.read_bytes() != original:
                raise RuntimeError("Catalogue changed before replacement")
            os.replace(pending_path, path)
        finally:
            pending_path.unlink(missing_ok=True)
    return backup_path


def apply(path):
    # Exclude other runs of this tool from read through replace. Keep the
    # lock file so concurrent processes always lock the same inode. Other
    # editors must not write to this catalogue while this tool is running.
    lock_path = path.with_name(f".{path.name}.audit-lock")
    fd = os.open(lock_path, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW | os.O_NONBLOCK, 0o600)
    try:
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            raise ValueError("Catalogue lock must be a regular file")
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as exc:
            raise RuntimeError("Another audit rewrite is already running on this catalogue") from exc
        apply_locked(path)
    finally:
        os.close(fd)


def apply_locked(path):
    original = path.read_bytes()
    d = load_catalogue(original)
    catalogue_ids(d)
    fables = {f["id"]: f for f in d["fables"]}
    applied = []

    def sub(fid, old, new, label):
        if fid not in fables:
            raise ValueError(f"{label}: expected fable {fid}")
        body = fables[fid]["body"]
        before = sum(p.count(old) for p in body)
        after = sum(p.count(new) for p in body)
        if before == 0 and after == 1:
            return  # already applied
        if before != 1 or after != 0:
            raise ValueError(f"{label}: missing or ambiguous exact match in {fid}")
        i = next(i for i, p in enumerate(body) if old in p)
        body[i] = body[i].replace(old, new, 1)
        applied.append(label)

    # --- byte-exact swaps (auditors quoted the current text) ---
    sub("boy-wolf", "Sickles clattered", "Rakes clattered", "sickles->rakes")
    sub("tortoise-hare", "A snail could outpace you", "A snail could beat you", "outpace->beat")
    sub("ant-grasshopper", "Two ants politely declined", "Two ants politely said no thank-you", "declined->no-thank-you")
    sub("wind-sun", "I send ships scudding across the sea", "I send ships racing across the sea", "scudding->racing")
    sub("belling-cat", "posted two sentries at the skirting board", "posted two guards at the skirting board", "sentries1->guards")
    sub("belling-cat", "The two sentries abandoned their post", "The two guards abandoned their post", "sentries2->guards")
    sub("wolf-crane", "one wrong move, one little snap, and it would all be over",
        "so she held her breath, and was quick, and very careful", "crane-menace-soften")
    sub("town-country-mouse", "Sweet wine in a golden cup.", "Sweet cordial in a golden cup.", "wine->cordial")
    sub("crow-pitcher", "the rain barrel at the farm (empty since spring)",
        "the water butt at the farm (empty since spring)", "rain-barrel->water-butt")
    sub("fox-grapes", "Somewhere behind the hedge, the blackbird made a small snuffly noise",
        "Somewhere behind the hedge, a blackbird made a small snuffly noise", "blackbird-a1")
    sub("fox-grapes", "a blackbird had been watching the whole performance",
        "the blackbird had been watching the whole performance", "blackbird-the")
    sub("ant-grasshopper", "And he sprang a little jig", "And he danced a little jig", "sprang->danced")
    sub("tortoise-hare", "pinecones", "pine cones", "pinecone->pine-cone")
    sub("tortoise-hare", "Then she said, quietly and clearly:", "At last she said, quietly and clearly:", "then-doubled")
    sub("boy-wolf", "and would only ever be a joke once", "and would only ever happen once", "joke-once")
    sub("crow-pitcher", "a clever thought began to hatch inside her clever head",
        "a clever thought began to hatch inside her quick head", "clever-clever")
    sub("wind-sun", "Before long he was mopping again", "Before long he was wiping his face again", "mopping-dup")

    if not applied:
        print("No catalogue changes needed.")
        return
    backup = write_catalogue(path, original, d)
    print(f"Applied {len(applied)} verified edits. Previous catalogue: {backup}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--path", type=Path, required=True, help="Path to the catalogue copy to update")
    args = parser.parse_args()
    try:
        apply(args.path)
    except (OSError, ValueError, KeyError, RuntimeError) as exc:
        parser.exit(1, f"Could not apply audit edits: {exc}\n")


if __name__ == "__main__":
    main()
