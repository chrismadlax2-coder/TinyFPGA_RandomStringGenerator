"""Simple serial monitor for TinyFPGA BX USB Serial (VID 1D50 / PID 6130)."""

import argparse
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
    parser = argparse.ArgumentParser(description="Read serial output from TinyFPGA BX.")
    parser.add_argument("-p", "--port", help="COM port (auto-detects TinyFPGA BX if omitted)")
    parser.add_argument("-b", "--baud", type=int, default=115200, help="Baud rate (default: 115200)")
    parser.add_argument("-n", "--lines", type=int, default=0, help="Stop after N lines (0 = run forever)")
    parser.add_argument("-t", "--timeout", type=float, default=10.0, help="Wait timeout in seconds when auto-detecting")
    parser.add_argument("--read-timeout", type=float, default=20.0, help="Serial readline timeout in seconds (default: 20)")
    args = parser.parse_args()

    deadline = time.time() + args.timeout
    ser = None
    while True:
        port_name = args.port or find_tinyfpga_port()
        if port_name:
            try:
                ser = serial.Serial(port_name, args.baud, timeout=args.read_timeout)
                break
            except serial.SerialException:
                if time.time() >= deadline:
                    raise
        elif time.time() >= deadline:
            print("Error: TinyFPGA BX USB Serial port (1D50:6130) not found.", file=sys.stderr)
            print("Available ports:", [p.device for p in serial.tools.list_ports.comports()], file=sys.stderr)
            return 1
        time.sleep(0.3)

    print(f"Connecting to {port_name} @ {args.baud} baud... (Ctrl+C to exit)", flush=True)
    count = 0
    try:
        with ser:
            ser.dtr = True
            while True:
                raw = ser.readline()
                if raw:
                    text = raw.decode("utf-8", errors="replace").rstrip("\r\n")
                    print(f"[{time.strftime('%H:%M:%S')}] ({len(text)} bytes) {text}", flush=True)
                    count += 1
                    if args.lines > 0 and count >= args.lines:
                        break
    except KeyboardInterrupt:
        print("\nStopped.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
