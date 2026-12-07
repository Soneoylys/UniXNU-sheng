"""Optimization levels of the sheng board parts in the iPadOS 27 native kernel.

The XNU core and the components that reuse its compile recipe (Adreno740, ShengUfs, ArmCpu, GopFramebuffer and the
others) take CFLAGS_DEVELOPMENTARM64: -O2 (XNU's own value); patches/xnu-12377/ipados27-speed makes it -O3 but is not in
board.toml patch_series since package run 47734202488 (656 KiB over with it). The board parts below are compiled by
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
    'board': '-O3',   # package/ board drivers and probes (build-gop-legacy-display-27.py, build-sheng-source-storage.py)
    # Package run 47729459408 was 1.19 MiB over with every part at -O3. The owner's order for lowering: rarely-run board
    # files, then Iris, then WiFi to -Oz; the runtime board drivers and the XNU core stay at -O3 as long as possible.
    'wifi': '-Oz',    # Ath12kWifi: ath12k, mac80211, cfg80211 (build-ath12k-wifi.py)
    'iris': '-Oz',    # QcomIris video codec driver and VideoToolbox host (build-qcom-iris.py, build-gop-legacy-display-27.py)
}

# Board source file stem -> flag on iPadOS. The initial group covers startup, firmware and diagnostics.
_RARELY_RUN = (
    'BootLog', 'BootLogDefaults', 'BootReset', 'BootProgress', 'BootUiTraceProbe', 'BootProcessProbe', 'BootProcessWorker',
    'BootWatchdogPolicy', 'BootDiagExport', 'BootLatencyTrace', 'BootFaultProbe', 'SourceRootPolicies', 'SourceRootBinding',
    'RootAnchor', 'WifiFirmware', 'BluetoothFirmware', 'AdspFirmware', 'FatVolume', 'MhiBoot', 'QcomMdt', 'QcomDevAuth',
    'AcceleratorABIProbe', 'AdrenoCompilerProbe', 'AdrenoPM4Probe', 'OriginalGPUClientABIProbe', 'OriginalGPUProviderProbe',
    'OfflineGPUBrokerProbe', 'MobileDisplayProviderProbe', 'IpadosWeakDefaults', 'BacklightProbe', 'DisplayTimingProbe',
    'KeyStoreProbe', 'ShengDpuObservation',
)
IPADOS_FILES = {stem: '-Oz' for stem in _RARELY_RUN}
IPADOS_FILES.update({
    # Package #41 exceeded the collection code window by one 16 KiB page.
    # These files cover GPU bring-up and control, display service setup and AudioReach messages.
    'GpuPowerProbe': '-Oz',
    'LegacyDisplayProbe': '-Os',
    'ShengAudioReach': '-Oz',
})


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
