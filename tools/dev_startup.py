# Kit startup script for run_dev.sh, passed with --exec.
#
# Registers every module's extension folder as a *user* collection, so the
# Extension Manager lists them under THIRD PARTY (tagged USER) instead of mixing
# them into the NVIDIA tab, as --ext-folder does. Then enables every extension
# found there. Kit watches these folders, so Python edits hot-reload.
import asyncio
import glob

import carb
import omni.ext
import omni.kit.app

MODULES_ROOT = "/opt/farol/modules"
EXT_FOLDER_GLOBS = [f"{MODULES_ROOT}/*/exts", f"{MODULES_ROOT}/*/source/exts"]
MAX_WAIT_UPDATES = 120


async def _register_and_enable():
    app = omni.kit.app.get_app()
    manager = app.get_extension_manager()

    folders = sorted(folder for pattern in EXT_FOLDER_GLOBS for folder in glob.glob(pattern))
    for folder in folders:
        manager.add_path(folder, omni.ext.ExtensionPathType.COLLECTION_USER)
        carb.log_warn(f"[farol-dev] extension folder: {folder}")

    # New paths are scanned on the next updates.
    expected = {path for folder in folders for path in glob.glob(f"{folder}/*/config/extension.toml")}
    found = []
    for _ in range(MAX_WAIT_UPDATES):
        await app.next_update_async()
        found = [ext for ext in manager.get_extensions() if ext["path"].startswith(MODULES_ROOT + "/")]
        if len(found) >= len(expected):
            break

    for ext in found:
        manager.set_extension_enabled_immediate(ext["id"], True)
        carb.log_warn(f"[farol-dev] enabled {ext['id']}")


asyncio.ensure_future(_register_and_enable())
