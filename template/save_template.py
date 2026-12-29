import json, os, sys, urllib.request
d = os.path.dirname(__file__)
readme = open(os.path.join(d, "template-readme.md")).read()
inp = {
  "name": "Qwen4-35B-A3B Abliterated Chat (llama.cpp + Open WebUI)",
  "imageName": "ghcr.io/prilojject/runpod-qwen4-abliterated-webui:latest",
  "isPublic": True,
  "isServerless": False,
  "containerDiskInGb": 30,
  "volumeInGb": 50,
  "volumeMountPath": "/workspace",
  "ports": "8080/http,8000/http,22/tcp",
  "dockerArgs": "",
  "env": [
    {"key": "MODEL_REPO", "value": "SC117/Qwen4-35B-A3B-abliterated-UD-GGUF"},
    {"key": "MODEL_REVISION", "value": "main"},
    {"key": "MODEL_INCLUDE", "value": "UD-Q3_K_XL/*.gguf"},
    {"key": "MMPROJ_FILE", "value": "mmproj-BF16.gguf"},
    {"key": "CTX_SIZE", "value": "65536"},
    {"key": "PARALLEL", "value": "1"},
    {"key": "REASONING_EFFORT", "value": ""},
    {"key": "LLAMA_API_KEY", "value": ""},
  ],
  "readme": readme,
  "category": "NVIDIA",
}
if os.path.exists(os.path.join(d, "saved.json")):
    inp["id"] = json.load(open(os.path.join(d, "saved.json")))["data"]["saveTemplate"]["id"]
protected = {"q8na8ssisb","w23uslny65","kxn19mrski","awwtrr4u2v","30imwr78w4","rcjmzpav7l","uzqw8snbk7","pyqjis8tft"}
assert inp.get("id") not in protected, "refusing to overwrite an existing template"
json.dump(inp, open(os.path.join(d, "runpod-template.json"), "w"), indent=2)
q = """mutation($i: SaveTemplateInput){ saveTemplate(input:$i){ id name isPublic imageName containerDiskInGb volumeInGb volumeMountPath ports isServerless env { key value } } }"""
r = urllib.request.Request("https://api.runpod.io/graphql", json.dumps({"query": q, "variables": {"i": inp}}).encode(),
    {"Authorization": "Bearer " + os.environ["RUNPOD_API_KEY"], "Content-Type": "application/json", "User-Agent": "rp-helper"})
out = urllib.request.urlopen(r, timeout=60).read().decode()
print(out)
open(os.path.join(d, "saved.json"), "w").write(out)
