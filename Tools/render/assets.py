"""Downloads the photo scans that the fireplace is made of into assets/: python3 assets.py
They are from Poly Haven (https://polyhaven.com) and free for any use (CC0)."""
import json, os, subprocess

here = os.path.dirname(os.path.abspath(__file__))
materials = "castle_brick_02_red rough_wood bark_willow_02 slate_floor_02 natural_walnut_veneer oak_veneer_01 hessian_230".split()
objects = "mantel_clock_01 brass_candleholders fancy_picture_frame_01 antique_ceramic_vase_01".split()
rooms = "fireplace lythwood_lounge".split()
get = ["curl", "-sSf", "-A", "texture-browser/1.0"]
wanted = []


def listing(name):
    return json.loads(subprocess.run(get + ["https://api.polyhaven.com/files/" + name], capture_output=True, check=True).stdout)


def want(url, path):
    path = os.path.normpath(os.path.join(here, "assets", path))
    assert path.startswith(os.path.join(here, "assets") + os.sep) and url.startswith("https://dl.polyhaven.org/"), url
    if not os.path.exists(path):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        wanted.append((url, path))


for name in materials:
    files = listing(name)
    for kind, short in (("Diffuse", "diff"), ("nor_gl", "nor"), ("Rough", "rough"), ("Displacement", "disp")):
        want(files[kind]["2k"]["jpg"]["url"], f"{name}/{short}.jpg")
for name in objects:
    model = listing(name)["gltf"]["2k"]["gltf"]
    want(model["url"], f"{name}/{name}.gltf")
    for path, part in model["include"].items():
        want(part["url"], f"{name}/{path}")
for name in rooms:
    want(listing(name)["hdri"]["2k"]["hdr"]["url"], name + ".hdr")
config = "".join(f'url = "{url}"\noutput = "{path}"\n' for url, path in wanted)
if wanted:
    subprocess.run(get + ["--parallel", "--parallel-max", "8", "-K", "-"], input=config, text=True, check=True)
print(len(wanted), "files downloaded")
