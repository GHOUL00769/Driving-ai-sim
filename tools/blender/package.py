"""Puts reports, previews, the scripts and instructions beside the processed models."""
import os, shutil, sys
out, reports, tools = sys.argv[1:4]
shutil.copytree(reports, os.path.join(out, "Reports"), dirs_exist_ok=True,
                ignore=shutil.ignore_patterns("Previews", ".g*"))
shutil.copytree(os.path.join(reports, "Previews"), os.path.join(out, "Previews"), dirs_exist_ok=True)
shutil.copytree(tools, os.path.join(out, "Tools"), dirs_exist_ok=True,
                ignore=shutil.ignore_patterns("__pycache__"))
for name in ("Cars", "Motorcycles", "Trucks", "Other_Vehicles"):
    os.makedirs(os.path.join(out, name), exist_ok=True)
