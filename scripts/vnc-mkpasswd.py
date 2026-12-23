#!/usr/bin/env python3.11
"""
vnc-mkpasswd.py - Generate a TigerVNC/RealVNC-compatible ~/.vnc/passwd
file WITHOUT depending on any vncpasswd/tigervncpasswd binary.

Why this exists: on Ubuntu 24.04's tigervnc packaging, neither
"vncpasswd" nor "tigervncpasswd" is reliably present under a
predictable name/path across builds - this caused a real production
crash loop. Rather than keep guessing binary names, this implements
the VNC password file format directly. It's a small, well-documented,
public algorithm used identically by every VNC implementation
(TigerVNC, RealVNC, TightVNC, libvncserver, x11vnc):

    1. The password is truncated/padded with null bytes to 8 bytes.
    2. It's encrypted with DES (single block, ECB - equivalent to CBC
       with a zero IV for one block) using a fixed, publicly known key:
       23 82 107 6 35 78 88 7 (decimal).
    3. TigerVNC's underlying DES implementation (d3des.c) uses a
       non-standard bit order, so when using a standards-compliant DES
       library (PyCryptodome here) the key bytes must be bit-reversed
       first. This is a well-documented, independently verified quirk
       (see e.g. github.com/AlexSnet/go-vnc, KarpelesLab/vncpasswd).
    4. The 8 raw encrypted bytes are written to the passwd file.

Usage: vnc-mkpasswd.py <plaintext_password_file> <output_passwd_file>
"""
import sys

from Crypto.Cipher import DES

# Fixed key used by every VNC implementation to obfuscate stored
# passwords (NOT a secret - this is public and the same in every
# VNC client/server on earth; it only obscures against casual viewing,
# it isn't meant to be cryptographically strong).
_FIXED_KEY = bytes([23, 82, 107, 6, 35, 78, 88, 7])


def _reverse_bits(byte: int) -> int:
    return int(f"{byte:08b}"[::-1], 2)


def _vnc_des_key() -> bytes:
    return bytes(_reverse_bits(b) for b in _FIXED_KEY)


def encrypt_vnc_password(password: bytes) -> bytes:
    padded = password[:8].ljust(8, b"\x00")
    cipher = DES.new(_vnc_des_key(), DES.MODE_ECB)
    return cipher.encrypt(padded)


def main() -> None:
    if len(sys.argv) != 3:
        print(
            "usage: vnc-mkpasswd.py <plaintext_password_file> <output_passwd_file>",
            file=sys.stderr,
        )
        sys.exit(2)

    in_path, out_path = sys.argv[1], sys.argv[2]

    with open(in_path, "rb") as f:
        password = f.read()

    if len(password) == 0:
        print("vnc-mkpasswd.py: refusing to encrypt an empty password", file=sys.stderr)
        sys.exit(1)

    encrypted = encrypt_vnc_password(password)

    with open(out_path, "wb") as f:
        f.write(encrypted)


if __name__ == "__main__":
    main()
