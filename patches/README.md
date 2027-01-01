# FlClash MG `v0.9.8-pre.1+2` candidate

The app is based on upstream `7fe521aa8125e8c4d75bacdaeb2084bf137f00a3`. Every build applies `concord-mg-v098.patch` to the locked Concord checkout `c6d556a108df6e2127832515b945c9c2cc086fa1`; do not change this gitlink just to stage the patch. The workflow publishes candidate artifacts only, not GitHub Releases.

The patch includes the legacy X365, Blackstone (both session fields), ViewTurbo, Shanlian, FastUP, and Ninja implementations and adds OPPA and BitBoo-specific VLESS transports. The synthetic original-release fixture exercises the production profile parser and outbound constructor; it does not dial any service. OPPA currently requires normal TLS verification and does not accept the reference client's separate chain-pin setting.

- **BitBoo D**: VLESS UUID suffixed with `#bitboo-D` and a PSK supplied as `xhttp-opts.headers.x-bitboo-psk` or `psk` in a VLESS share link. Encode the `#` as `%23` in link userinfo. TLS server verification is required.
- **BitBoo R**: VLESS UUID suffixed with `#bitboo-R`; supply an issued identity header in `xhttp-opts.headers.x-bitboo-header` (or import the header from a link) and set `certificate` and `private-key` in the profile. The ordinary TLS trust configuration must validate the server. No bundled client credentials are used. Keep private keys local; link export is not a backup mechanism for BitBoo R credentials.

Validation levels: build/config acceptance, local fixture exchange, and live node interoperability are separate. The platform config fixture does not replace native packaging and does not validate platform-specific VPN startup. Keep the official Android, iOS, HarmonyOS, Linux, macOS, and Windows matrix enabled.
