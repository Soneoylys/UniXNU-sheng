"""Optimization levels of the sheng board parts in the iPadOS 27 native kernel.

The XNU core and the components that reuse its compile recipe (Adreno740, ShengUfs, ArmCpu, GopFramebuffer and the
others) take CFLAGS_DEVELOPMENTARM64 from patches/xnu-12377/ipados27-speed. The board parts below are compiled by
this repository's scripts. All native code of the 24A446 collection must fit between the retained kext code and the
collection __DATA (XnuPrelink fileset_layout.py), so a part that does not fit at -O3 is lowered here, the part with
the least effect on speed first.

SHENG_OPT_<PART> (BOARD, WIFI, IRIS) overrides a part's level, and SHENG_OPT_FILE_<stem> one board source file.
macOS keeps the flags each script had before.
"""
import os

MACOS = os.environ.get('UNIXNU_XNU_TARGET') == 'macosx'

# Part -> clang optimization flag on iPadOS.
IPADOS = {
    'board': '-O3',   # package/ board drivers and probes (build-gop-legacy-display-27.py)
    'wifi': '-O3',    # Ath12kWifi: ath12k, mac80211, cfg80211 (build-ath12k-wifi.py)
    'iris': '-O3',    # QcomIris video codec driver and VideoToolbox host (build-qcom-iris.py, build-gop-legacy-display-27.py)
}

# Board source file stem -> flag on iPadOS, for files whose code runs rarely (boot, diagnostics) and can be smaller.
IPADOS_FILES = {}


def level(part, macos_flag):
    """The flag of one part: macos_flag on macOS (None: no flag of its own), otherwise the iPadOS level."""
    if MACOS:
        return macos_flag
    return os.environ.get('SHENG_OPT_' + part.upper(), IPADOS[part])


def board_file(stem, macos_flag=None):
    """The flag of one board source file."""
    if MACOS:
        return macos_flag
    return os.environ.get('SHENG_OPT_FILE_' + stem, IPADOS_FILES.get(stem, level('board', macos_flag)))
