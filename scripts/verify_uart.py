"""Verify 15-second 256-byte [0-9A-Z] random string output over UART or USB Serial."""

import argparse
import re
import sys
import time
import serial
import serial.tools.list_ports


def find_tinyfpga_port() -> str | None:
    for port in serial.tools.list_ports.comports():
        if port.vid == 0x1D50 and port.pid == 0x6130:
            return port.device
    return None


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate 256-byte [0-9A-Z] random strings from TinyFPGA BX.")
    parser.add_argument("-p", "--port", help="COM port (e.g. COM23). Auto-detects TinyFPGA USB Serial if omitted.")
    parser.add_argument("-b", "--baud", type=int, default=115200, help="Baud rate (default: 115200)")
    parser.add_argument("-n", "--count", type=int, default=2, help="Number of bursts to validate (default: 2)")
    parser.add_argument("--read-timeout", type=float, default=20.0, help="Per-line timeout in seconds (default: 20)")
    args = parser.parse_args()

    port_name = args.port or find_tinyfpga_port()
    if not port_name:
        print("Error: No target COM port specified or TinyFPGA BX USB port not found.", file=sys.stderr)
        print("Available ports:", [p.device for p in serial.tools.list_ports.comports()], file=sys.stderr)
        return 1

    samples = []
    print(f"Listening on {port_name} @ {args.baud} 8N1 for {args.count} burst(s)...", flush=True)
    with serial.Serial(port_name, args.baud, timeout=args.read_timeout) as ser:
        ser.dtr = True
        ser.reset_input_buffer()
        while len(samples) < args.count:
            raw = ser.readline()
            t = time.time()
            if not raw:
                print("FAIL: Timed out waiting for data.", file=sys.stderr)
                return 1
            has_crlf = raw.endswith(b"\r\n")
            text = raw.decode("ascii", errors="replace").rstrip("\r\n")
            valid = bool(re.fullmatch(r"[0-9A-Z]{256}", text))
            samples.append((t, len(text), has_crlf, valid, text))
            ts = time.strftime("%H:%M:%S", time.localtime(t))
            print(f"[{ts}] len={len(text)} crlf={has_crlf} valid_09AZ_256={valid}", flush=True)
            print(f"  {text}", flush=True)

    ok = all(s[1] == 256 and s[2] and s[3] for s in samples)
    if len(samples) >= 2:
        intervals = [samples[i][0] - samples[i - 1][0] for i in range(1, len(samples))]
        diffs = sum(a != b for a, b in zip(samples[0][4], samples[1][4]))
        all_chars = "".join(s[4] for s in samples)
        digits = sum(c.isdigit() for c in all_chars)
        letters = sum(c.isalpha() for c in all_chars)
        total = len(all_chars)
        print("--- SUMMARY ---")
        print("Intervals (s):", ", ".join(f"{dt:.2f}" for dt in intervals))
        print(f"Diffs (burst 1 vs 2): {diffs}/256")
        print(
            f"Distribution ({total} chars): "
            f"{digits} digits ({digits / total * 100:.1f}%, expected 27.8%), "
            f"{letters} uppercase ({letters / total * 100:.1f}%, expected 72.2%)"
        )
        ok = ok and all(14.0 <= dt <= 16.0 for dt in intervals) and diffs > 200

    print("OVERALL:", "PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
