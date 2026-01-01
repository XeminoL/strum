import os
import shutil
import subprocess
import sys
import wave
from pathlib import Path

ROOT = Path(__file__).resolve().parent
BUILD = ROOT / "build"
RTL = ["strum_core", "sample_sync", "sample_fifo", "channelizer", "cordic", "solver", "seq_mul", "seq_div"]
UNIT_TESTS = {
    "seq_mul": ["seq_mul"],
    "seq_div": ["seq_div"],
    "fifo_sync": ["sample_sync", "sample_fifo"],
    "cordic": ["cordic"],
}
CXX = os.environ.get("CXX", "g++")
CXXFLAGS = ["-std=c++20", "-O3", "-w"]
VERILATOR_ROOT = Path(os.environ.get("VERILATOR_ROOT", "C:/msys64/mingw64/share/verilator"))
VERILATOR = os.environ.get("VERILATOR", "verilator_bin" if os.name == "nt" else "verilator")
VERILATOR_FLAGS = ["--cc", "-O3", "--x-assign", "fast", "--x-initial", "fast", "--noassert",
                   "-Wno-EOFNEWLINE", "--top-module", "strum_core"]
EMSDK = Path(os.environ.get("EMSDK", Path.home() / "tools" / "emsdk"))
VIVADO = os.environ.get("VIVADO", "D:/Vivado/2025.1/Vivado/bin/vivado.bat")
WASM_EXPORTS = "_strum_start,_strum_input,_strum_run,_strum_events,_strum_cycles,_malloc"
EXE = ".exe" if os.name == "nt" else ""
REPORT_DROP = ("| Date", "| Host", "| Command")


def sh(cmd, cwd=ROOT, env=None, out=None):
    print("$", " ".join(str(c) for c in cmd))
    with open(out, "w") if out else open(os.devnull, "w") as f:
        subprocess.run([str(c) for c in cmd], cwd=cwd, env=env, check=True, stdout=f if out else None)


def rtl_files():
    return [ROOT / "rtl" / f"{m}.v" for m in RTL]


def verilator_env():
    env = dict(os.environ, VERILATOR_ROOT=str(VERILATOR_ROOT))
    return env


def tables():
    BUILD.mkdir(exist_ok=True)
    sh([CXX, *CXXFLAGS, "-o", BUILD / f"gen_tables{EXE}", "golden/gen_tables.cpp"])
    vh = ROOT / "rtl" / "tables.vh"
    sh([BUILD / f"gen_tables{EXE}"], out=vh)
    vh.write_bytes(vh.read_bytes().replace(b"\r\n", b"\n"))


def model():
    BUILD.mkdir(exist_ok=True)
    sh([CXX, *CXXFLAGS, "-o", BUILD / f"run_model{EXE}", "golden/run_model.cpp"])


def unit():
    tb = BUILD / "tb"
    tb.mkdir(parents=True, exist_ok=True)
    sh([CXX, *CXXFLAGS, "-Igolden", "-o", BUILD / f"cordic_vectors{EXE}", "verify/cordic_vectors.cpp"])
    sh([BUILD / f"cordic_vectors{EXE}"], out=tb / "cordic_vectors.hex")
    sh([CXX, *CXXFLAGS, "-o", BUILD / f"div_vectors{EXE}", "verify/div_vectors.cpp"])
    sh([BUILD / f"div_vectors{EXE}"], out=tb / "div_vectors.hex")
    for name, mods in UNIT_TESTS.items():
        sh(["iverilog", "-g2005", "-Irtl", "-o", tb / f"{name}.vvp", f"verify/tb_{name}.v", *[f"rtl/{m}.v" for m in mods]])
        sh(["vvp", "-n", f"{name}.vvp"], cwd=tb, out=None)


def lint():
    sh([VERILATOR, "--lint-only", "-Wall", "-Wno-EOFNEWLINE", "-Irtl", "--top-module", "strum_core",
        ROOT / "verify" / "lint.vlt", *rtl_files()], env=verilator_env())


def verilate():
    out = BUILD / "vl"
    shutil.rmtree(out, ignore_errors=True)
    sh([VERILATOR, *VERILATOR_FLAGS, "-Irtl", "--Mdir", out, *rtl_files()], env=verilator_env())
    return out


def vl_sources(out):
    inc = VERILATOR_ROOT / "include"
    return [*sorted(out.glob("Vstrum_core*.cpp")), inc / "verilated.cpp", inc / "verilated_threads.cpp"], \
        ["-I" + str(out), "-I" + str(inc), "-I" + str(inc / "vltstd"), "-Igolden"]


def rtl():
    src, inc = vl_sources(verilate())
    sh([CXX, *CXXFLAGS, "-march=native", *inc, "-o", BUILD / f"rtl_run{EXE}", "verify/rtl_run.cpp", *src])


def wasm():
    out = BUILD / "vl"
    if not out.exists():
        verilate()
    src, inc = vl_sources(out)
    emxx = EMSDK / "upstream" / "emscripten" / ("em++.exe" if os.name == "nt" else "em++")
    env = dict(os.environ, EMSDK=str(EMSDK), EM_CONFIG=str(EMSDK / ".emscripten"))
    sh([emxx, *CXXFLAGS, "-DVL_IGNORE_UNKNOWN_ARCH", "-include", "type_traits", *inc, "bridge/strum_api.cpp", *src,
        "-o", ROOT / "browser" / "strum_core.js", "-sSINGLE_FILE=1", "-sMODULARIZE=1", "-sEXPORT_NAME=StrumCore",
        "-sENVIRONMENT=web,worker,node", "-sALLOW_MEMORY_GROWTH=1", f"-sEXPORTED_FUNCTIONS={WASM_EXPORTS}",
        "-sEXPORTED_RUNTIME_METHODS=HEAP16,HEAP32"], env=env)


def check(wavs):
    for wav in wavs:
        with wave.open(wav) as w:
            channels = w.getnchannels()
        for channel in range(channels):
            a, b = BUILD / "check_model.txt", BUILD / "check_rtl.txt"
            sh([BUILD / f"run_model{EXE}", wav, channel, "phases"], out=a)
            sh([BUILD / f"rtl_run{EXE}", wav, channel, "phases"], out=b)
            same = a.read_bytes() == b.read_bytes()
            print(f"{Path(wav).name} channel {channel}: {'identical' if same else 'DIFFERENT'}")
            if not same:
                sys.exit(1)


def scrub():
    for report in (ROOT / "fpga" / "reports").glob("*.txt"):
        lines = report.read_text().splitlines()
        keep = [l for l in lines if not l.startswith(REPORT_DROP)]
        report.write_text("\n".join(keep).rstrip(), newline="\n")


def fpga():
    work = BUILD / "vivado"
    work.mkdir(parents=True, exist_ok=True)
    sh([VIVADO, "-mode", "batch", "-nojournal", "-nolog", "-source", ROOT / "fpga" / "synth.tcl"], cwd=work)
    scrub()


def main():
    steps = {"tables": tables, "model": model, "lint": lint, "unit": unit, "rtl": rtl, "wasm": wasm, "fpga": fpga, "scrub": scrub}
    what = sys.argv[1] if len(sys.argv) > 1 else "all"
    if what == "check":
        check(sys.argv[2:])
    elif what == "all":
        for name in ("tables", "model", "lint", "unit", "rtl", "wasm"):
            steps[name]()
    else:
        steps[what]()


main()