# SPDX-License-Identifier: MIT
"""Stand-in for the `sha3` module normally provided by safe-pysha3.

safe-pysha3 is a C extension with no prebuilt Windows wheel. Halmos depends on
it through `eth-hash[pysha3]`. On a Windows machine without a C toolchain this
module provides the same `keccak_256` constructor using pycryptodome, which
ships prebuilt wheels. Only the constructors that eth-hash uses are provided.
"""

from Crypto.Hash import keccak as _keccak


class _Keccak:
    def __init__(self, bits, data=b""):
        self._bits = bits
        self._h = _keccak.new(digest_bits=bits)
        if data:
            self._h.update(data)

    def update(self, data):
        self._h.update(data)

    def digest(self):
        return self._h.digest()

    def hexdigest(self):
        return self._h.hexdigest()

    def copy(self):
        raise NotImplementedError("copy() is not supported by the Windows sha3 shim")


def keccak_256(data=b""):
    return _Keccak(256, data)


def keccak_512(data=b""):
    return _Keccak(512, data)
