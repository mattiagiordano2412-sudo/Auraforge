#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 - <<'PY'
import plistlib
from pathlib import Path
expected={'App':{'CA92.1','1C8F.1'},'Widgets':{'1C8F.1'}}
for target,reasons in expected.items():
    p=Path(target)/'PrivacyInfo.xcprivacy'
    manifest=plistlib.loads(p.read_bytes())
    categories={x['NSPrivacyAccessedAPIType']:set(x['NSPrivacyAccessedAPITypeReasons']) for x in manifest['NSPrivacyAccessedAPITypes']}
    assert categories['NSPrivacyAccessedAPICategoryUserDefaults']==reasons, target
    assert manifest['NSPrivacyTracking'] is False
    assert f'path: {target}/PrivacyInfo.xcprivacy\n        buildPhase: resources' in Path('project.yml').read_text(),target
    print(target,'UserDefaults reason declarations verified')
PY
