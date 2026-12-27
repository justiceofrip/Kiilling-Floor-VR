"""Build KFVRGameplay.u in an isolated copy of the installed KF SDK runtime and run live tests."""
import argparse, hashlib, json, pathlib, re, shutil, subprocess, time

ROOT = pathlib.Path(__file__).resolve().parents[1]

TESTS = [
    ('scar-tests', 'KFVRSCARTests', 'KFVR_SCAR_TEST_RESULT'),
    ('pistol-tests', 'KFVRPistolTests', 'KFVR_PISTOL_TEST_RESULT'),
    ('pose-tests', 'KFVRReloadPoseTests', 'KFVR_POSE_TEST_RESULT'),
    ('magazine-tests', 'KFVRMagazineTests', 'KFVR_MAG_TEST_RESULT'),
    ('insertion-tests', 'KFVRMagazineInsertionTests', 'KFVR_MAG_INSERT_TEST_RESULT'),
    ('magazine-guide', 'KFVRMagazineGuideTests', 'KFVR_MAG_GUIDE_TEST_RESULT'),
    ('magazine-pull', 'KFVRMagazinePullTests', 'KFVR_MAG_PULL_TEST_RESULT'),
    ('action-rail-tests', 'KFVRActionRailTests', 'KFVR_ACTION_RAIL_TEST_RESULT'),
    ('support-tests', 'KFVRPoseMathTests', 'KFVR_SUPPORT_TEST_RESULT'),
    ('support-grip-tests', 'KFVRSupportGripTests', 'KFVR_SUPPORT_GRIP_TEST_RESULT'),
    ('melee-tests', 'KFVRMeleeTests', 'KFVR_MELEE_TEST_RESULT'),
    ('dual-tests', 'KFVRDualFeedTests', 'KFVR_DUAL_TEST_RESULT'),
    ('dual-magazine-tests', 'KFVRDualMagazineTests', 'KFVR_DUAL_MAG_TEST_RESULT'),
    ('arm-tests', 'KFVRArmMathTests', 'KFVR_ARM_TEST_RESULT'),
    ('body-ik-tests', 'KFVRBodyIKTests', 'KFVR_BODY_IK_TEST_RESULT'),
    ('features-tests', 'KFVRFeaturesTests', 'KFVR_FEATURES_TEST_RESULT'),
    ('chamber-tests', 'KFVRChamberTests', 'KFVR_CHAMBER_TEST_RESULT'),
    ('native-vr-tests', 'KFVRNativeVRTests', 'KFVR_NATIVE_VR_TEST_RESULT'),
    ('throw-tests', 'KFVRThrowMotionTests', 'KFVR_THROW_RESULT'),
]


def build(game, skip_tests=False):
    source = game / 'System'
    work = ROOT / 'local/compiler'
    system = work / 'System'
    system.mkdir(parents=True, exist_ok=True)
    if not (source / 'ucc.exe').exists():
        raise FileNotFoundError('Install official Killing Floor SDK (Steam app 1260) to obtain ucc.exe')

    for p in source.iterdir():
        if not p.is_file() or (p.suffix.lower() not in ['.dll', '.u', '.int'] and p.name.lower() != 'ucc.exe'):
            continue
        if p.name.lower() == 'kfvrgameplay.u':
            continue
        dest = system / p.name
        if not dest.exists() or dest.stat().st_size != p.stat().st_size or dest.stat().st_mtime_ns != p.stat().st_mtime_ns:
            shutil.copy2(p, dest)

    configuration = (source / 'Default.ini').read_text(encoding='utf-8-sig')
    lines = []
    for line in configuration.splitlines():
        if line.lower().startswith('editpackages='):
            name = line.split('=', 1)[1].strip()
            if not (system / (name + '.u')).exists():
                continue
        if line.lower().startswith('paths='):
            value = line.split('=', 1)[1].strip().replace('\\', '/')
            if value.lower().startswith('../system/'):
                line = 'Paths=../System/*.u'
            elif value.startswith('../'):
                line = 'Paths=' + str(game / value[3:])
        lines.append(line)
    last = max(i for i, line in enumerate(lines) if line.lower().startswith('editpackages='))
    lines.insert(last + 1, 'EditPackages=KFVRGameplay')
    configuration = '\n'.join(lines) + '\n'
    for name in ['KFVRMake.ini', 'Default.ini', 'KillingFloor.ini']:
        (system / name).write_text(configuration)
    shutil.copy2(source / 'defuser.ini', system / 'User.ini')

    package_sources = (work / 'KFVRGameplay').resolve()
    if package_sources.exists():
        for stale in package_sources.rglob('*'):
            if stale.is_file() and stale.suffix.lower() in ['.uc', '.lwo', '.psk', '.psa', '.tga', '.wav']:
                if not stale.resolve().is_relative_to(package_sources):
                    raise ValueError('Compiler source escaped package')
                if not (ROOT / 'unrealscript/KFVRGameplay' / stale.relative_to(package_sources)).exists():
                    stale.unlink()

    for p in (ROOT / 'unrealscript').rglob('*'):
        if not p.is_file() or p.suffix.lower() not in ['.uc', '.lwo', '.psk', '.psa', '.tga', '.wav']:
            continue
        dest = work / p.relative_to(ROOT / 'unrealscript')
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(p, dest)

    package = system / 'KFVRGameplay.u'
    package.unlink(missing_ok=True)
    reports = ROOT / 'reports'
    reports.mkdir(exist_ok=True)

    build_start = time.time()
    result = subprocess.run([str(system / 'ucc.exe'), 'make', 'ini=KFVRMake.ini', '-unattended'],
                            cwd=system, capture_output=True, timeout=90)
    output = (result.stdout + result.stderr).decode('utf-8', errors='replace')
    (reports / 'unrealscript-make.log').write_text(output, encoding='utf-8')
    print('\n'.join(line for line in output[-4000:].splitlines() if 'SteamID' not in line and line.strip()))
    if result.returncode or not package.exists():
        raise RuntimeError('ucc make failed; see reports/unrealscript-make.log')
    if package.stat().st_mtime < build_start - 2.0:
        raise RuntimeError('KFVRGameplay.u was not freshly compiled by ucc make (stale file detected)')

    checks = {}
    if not skip_tests:
        for label, cmd, token in TESTS:
            r = subprocess.run([str(system / 'ucc.exe'), 'KFVRGameplay.' + cmd, 'ini=KFVRMake.ini'],
                               cwd=system, capture_output=True, timeout=90)
            out = (r.stdout + r.stderr).decode('utf-8', errors='replace')
            (reports / f'unrealscript-{label}.log').write_text(out, encoding='utf-8')
            m = re.search(token + r' checks=(\d+) failures=0', out)
            if r.returncode or not m:
                raise RuntimeError(f'{cmd} failed; see reports/unrealscript-{label}.log')
            checks[label] = int(m.group(1))
            print(f'  PASS {cmd}: {m.group(1)} checks')

    out_dir = ROOT / 'build/unrealscript'
    out_dir.mkdir(parents=True, exist_ok=True)
    shutil.copy2(package, out_dir / package.name)
    (reports / 'unrealscript-build.json').write_text(json.dumps(dict(
        game=str(game),
        package=str(out_dir / package.name),
        package_sha256=hashlib.sha256(package.read_bytes()).hexdigest(),
        checks=checks,
    ), indent=2))
    print(f'Built {out_dir / package.name} ({sum(checks.values())} UnrealScript checks passed).')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--game', type=pathlib.Path, required=True)
    parser.add_argument('--skip-tests', action='store_true')
    args = parser.parse_args()
    build(args.game.resolve(), args.skip_tests)
