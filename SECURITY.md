# Security

This library is not audited and has not been used on mainnet. `docs/REVIEW.md` is the author's
own review; `README.md`, section "Scope", lists what is not covered.

## Reporting a problem

Report a suspected vulnerability privately through GitHub: on the repository page, "Security",
then "Report a vulnerability" (a private security advisory). If that option is not available,
open an issue that says only that you have a security report, without details, and a private
channel will be arranged.

Please include the affected file and function, the version or commit, and a test or a sequence
of calls that shows the problem. Reports are handled by one maintainer on a best-effort basis;
there is no bounty programme.

## Scope

In scope:

- the Solidity sources under `src/`: an encoding or decoding that differs from the documented
  layout, a unit conversion or asset id formula that returns a wrong value, a read wrapper that
  accepts a malformed response, an error in the accounting of the reference vault beyond the
  properties stated in `docs/REVIEW.md`, section 4;
- a statement in `README.md`, `proofs/PROPERTIES.md` or `docs/` that the repository does not
  support.

Out of scope:

- the behaviour of HyperCore, HyperEVM, the CoreWriter contract and the read precompiles
  themselves;
- the documented properties of the reference vault: the trusted manager, execution at the last
  reported value, redemptions limited to idle assets;
- contracts that integrate the library;
- the tools under `tools/` and `script/` when run against anything other than testnet.

## Supported versions

The latest tagged release.
