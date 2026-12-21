#!/usr/bin/env python3
"""Silk city worksheet importer (docs/SILK_CITY_SYSTEMS.md).

Reads the owner's worksheet, as exported from the Sheet to .xlsx with the template's headers
(drafts/silk_city/worksheet_template.xlsx), and writes the text into data:

  * "Places and people", column "Barks (one per line)": one bark per line -> data/barks.json pools[<ID>].
    A line may start with a situation id and a colon ("idle_night: ...") to file it under that situation;
    other lines go under "party_passes". An empty cell keeps the "[PLACEHOLDER <ID> bark]" slot.
  * "Places and people", column "Dialogue / notes": free text -> data/dialogue/sc_sheet_<NNN>.json, a one-node
    stub conversation (speaker = the row's Name) for every NPC / Guard / Wanderer / Cat row, and every row a
    unit speaks for (barks.json "speakers": the guild master SC-033, the tavern people SC-032). "To write" or an
    empty cell keeps the "[PLACEHOLDER <ID> dialogue]" stub. Units point at these stubs only where data says so.
  * "Guard barks", column "Your line" (one per line) -> data/barks.json pools["guard"][<situation id>].
  * "Main quest beats", column "Your text" -> data/silk_main_text.json {"A1": text, ...} and the text of each
    stage of data/quests/sc_main_a.json / sc_main_b.json whose "text_slot" names that beat.

    python3 tools/import_silk_worksheet.py [worksheet.xlsx]      # default: the template
    python3 tools/import_silk_worksheet.py --check sheet.xlsx    # report only, write nothing

Needs openpyxl (pip install openpyxl). Re-running is safe: settings, speakers and roles in barks.json are kept.
"""
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEMPLATE = os.path.join(ROOT, "drafts", "silk_city", "worksheet_template.xlsx")
BARKS = os.path.join(ROOT, "data", "barks.json")
DIALOGUE_DIR = os.path.join(ROOT, "data", "dialogue")
MAIN_TEXT = os.path.join(ROOT, "data", "silk_main_text.json")

PERSON_KINDS = {"NPC", "Guard", "Wanderer", "Cat"}
UNWRITTEN = {"", "to write"}
# "Guard barks" sheet situation text -> situation id (data/barks.json "situations").
GUARD_SITUATIONS = {
    "idle, day": "idle_day", "idle, night": "idle_night", "party passes": "party_passes",
    "vermin quest active": "quest_vermin", "after path a success": "after_a", "after path b success": "after_b",
    "party wanted (after crime)": "wanted", "arrest": "arrest", "jail escape spotted": "escape",
    "cat nearby": "cat_nearby",
}


def placeholder(sid, what):
    return "[PLACEHOLDER %s %s]" % (sid, what)


def cell_lines(v):
    if v is None:
        return []
    return [l.strip() for l in str(v).splitlines() if l.strip()]


def header_index(ws):
    heads = [str(c.value or "").strip() for c in ws[1]]
    def col(prefix):
        for i, h in enumerate(heads):
            if h.lower().startswith(prefix.lower()):
                return i
        raise SystemExit("worksheet %r: no column starting %r" % (ws.title, prefix))
    return col


def sheet_num(sid):
    return sid.split("-")[1]


def read(path):
    import openpyxl
    wb = openpyxl.load_workbook(path, data_only=True)
    people = []
    ws = wb["Places and people"]
    col = header_index(ws)
    ci = {k: col(k) for k in ["ID", "Kind", "Name", "Room", "Main quest path", "Barks", "Dialogue"]}
    for r in ws.iter_rows(min_row=2, values_only=True):
        sid = str(r[ci["ID"]] or "").strip()
        if not re.match(r"^SC-\d{3}$", sid):
            continue
        people.append({k: r[i] for k, i in ci.items()})
    guards = {}
    ws = wb["Guard barks"]
    col = header_index(ws)
    si, li = col("Situation"), col("Your line")
    for r in ws.iter_rows(min_row=2, values_only=True):
        sit = GUARD_SITUATIONS.get(str(r[si] or "").strip().lower())
        if sit:
            guards[sit] = cell_lines(r[li])
    beats = {}
    ws = wb["Main quest beats"]
    col = header_index(ws)
    pi, sti, ti = col("Path"), col("Step"), col("Your text")
    for r in ws.iter_rows(min_row=2, values_only=True):
        key = "%s%s" % (str(r[pi] or "").strip(), str(r[sti] or "").strip())
        if key.strip():
            beats[key] = "" if str(r[ti] or "").strip().lower() in UNWRITTEN else str(r[ti]).strip()
    return people, guards, beats


def main(argv):
    check = "--check" in argv
    args = [a for a in argv if not a.startswith("--")]
    path = args[0] if args else TEMPLATE
    people, guards, beats = read(path)
    barks = json.load(open(BARKS, encoding="utf-8")) if os.path.exists(BARKS) else {}
    sits = [s["id"] for s in barks.get("situations", [])] or list(GUARD_SITUATIONS.values())
    pools = barks.setdefault("pools", {})
    units = json.load(open(os.path.join(ROOT, "data", "units.json"), encoding="utf-8"))
    spoken = set(str(v) for v in barks.get("speakers", {}).values())   # rows a unit speaks for (guild, tavern)
    wrote, slots = 0, 0
    for p in people:
        sid = str(p["ID"]).strip()
        kind = str(p["Kind"] or "").strip()
        if kind not in PERSON_KINDS and sid not in spoken:
            continue
        pool = {}
        for line in cell_lines(p["Barks"]):
            m = re.match(r"^([a-z_]+)\s*:\s*(.+)$", line)
            if m and m.group(1) in sits:
                pool.setdefault(m.group(1), []).append(m.group(2))
            else:
                pool.setdefault("party_passes", []).append(line)
        if not pool:
            pool = {"party_passes": [placeholder(sid, "bark")]}
            slots += 1
        else:
            wrote += 1
        if kind == "Cat" and "pet" not in pool:
            pool["pet"] = [placeholder(sid, "pet")]
        pools[sid] = pool
        text = str(p["Dialogue"] or "").strip()
        if text.lower() in UNWRITTEN:
            text = placeholder(sid, "dialogue")
        name = re.sub(r"\s*\(.*\)\s*$", "", str(p["Name"] or "")).replace("[New] ", "").strip()
        if kind not in PERSON_KINDS:   # a place row spoken for by a unit: that unit's name
            uid = next((u for u, v in barks.get("speakers", {}).items() if str(v) == sid), "")
            name = str(units.get(uid, {}).get("name", name))
        stub = {"format": 1, "_doc": "Worksheet %s (tools/import_silk_worksheet.py writes this file; edit the worksheet)." % sid,
                "folder": "Silk city worksheet", "sheet_id": sid, "start": "a",
                "nodes": {"a": {"speaker": name, "text": text, "choices": [{"text": "[PLACEHOLDER %s leave]" % sid, "next": ""}]}}}
        if not check:
            with open(os.path.join(DIALOGUE_DIR, "sc_sheet_%s.json" % sheet_num(sid)), "w", encoding="utf-8") as f:
                json.dump(stub, f, indent="\t", ensure_ascii=False)
                f.write("\n")
    gpool = pools.setdefault("guard", {})
    for sit in GUARD_SITUATIONS.values():
        lines = guards.get(sit, [])
        gpool[sit] = lines if lines else [placeholder("guard " + sit, "bark")]
    barks["pools"] = dict(sorted(pools.items()))
    text_out = {"_doc": "Main quest beat text from the worksheet's 'Main quest beats' sheet, keyed Path+Step "
                "(A1..A7, B1..B4, A/B5, A/B6, Fail-). Quest stages name their slot in \"text_slot\". Written by "
                "tools/import_silk_worksheet.py.", "beats": beats}
    if check:
        print("[import] %d people rows (%d with barks), %d guard situations with lines, %d beats written" %
              (len([p for p in people if str(p['Kind'] or '').strip() in PERSON_KINDS]), wrote,
               len([g for g in guards.values() if g]), len([b for b in beats.values() if b])))
        return
    with open(BARKS, "w", encoding="utf-8") as f:
        json.dump(barks, f, indent="\t", ensure_ascii=False)
        f.write("\n")
    with open(MAIN_TEXT, "w", encoding="utf-8") as f:
        json.dump(text_out, f, indent="\t", ensure_ascii=False)
        f.write("\n")
    for q in ("sc_main_a", "sc_main_b"):   # quest stage text from the beats (each stage names its text_slot)
        qp = os.path.join(ROOT, "data", "quests", q + ".json")
        if not os.path.exists(qp):
            continue
        qd = json.load(open(qp, encoding="utf-8"))
        for st in qd.get("stages", []):
            slot = st.get("text_slot", "")
            if slot:
                st["text"] = beats.get(slot) or placeholder("main " + slot, "").replace(" ]", "]")
        with open(qp, "w", encoding="utf-8") as f:
            json.dump(qd, f, indent="\t", ensure_ascii=False)
            f.write("\n")
    print("[import] %s: %d bark pools from the sheet, %d placeholder pools, guard pool %d situations, %d beats"
          % (os.path.basename(path), wrote, slots, len(GUARD_SITUATIONS), len(beats)))


if __name__ == "__main__":
    main(sys.argv[1:])
