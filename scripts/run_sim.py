"""Run Icarus Verilog unit simulation for rand_str_gen + buf_tx + uart_tx via Apio."""

from pathlib import Path
import subprocess
import sys


def main() -> int:
    root = Path(__file__).resolve().parent.parent
    build_dir = root / "_build"
    build_dir.mkdir(exist_ok=True)
    sim_out = build_dir / "sim_rand.out"

    compile_cmd = [
        "apio", "raw", "--", "iverilog", "-g2012", "-s", "rand_str_tb",
        "-o", str(sim_out),
        "rtl/rand_str_gen.v",
        "rtl/buf_tx.v",
        "rtl/uart_tx.v",
        "tb/rand_str_tb.v",
    ]
    run_cmd = ["apio", "raw", "--", "vvp", str(sim_out)]

    subprocess.run(compile_cmd, cwd=root, check=True)
    subprocess.run(run_cmd, cwd=root, check=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
