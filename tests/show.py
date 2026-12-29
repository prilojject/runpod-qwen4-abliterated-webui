import json, sys
d = json.load(open(sys.argv[1]))
if "choices" in d:
    m = d["choices"][0]["message"]
    print("usage", d.get("usage")); print("timings", json.dumps(d.get("timings")))
    print("reasoning_content:", repr((m.get("reasoning_content") or "")[:400]))
    print("content:", (m.get("content") or "")[:900])
    print("finish", d["choices"][0].get("finish_reason"))
else:
    print("build", d.get("build_info"), "n_ctx", d.get("default_generation_settings", {}).get("n_ctx"), "slots", d.get("total_slots"))
    print("template head:", (d.get("chat_template") or "")[:300].replace("\n", " "))
    print("modalities", d.get("modalities"))
