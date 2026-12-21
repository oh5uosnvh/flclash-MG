use concord_config::{Capabilities, LoadOptions, Platform, ProxyKind, load};
use concord_proxy::{BuildCtx, build_outbound};
use concord_tls::TrustStore;

fn test_tasks() -> concord_common::Tasks {
    let handle = tokio::runtime::Handle::current();
    concord_common::Tasks::new(Default::default(), Default::default(), handle)
}

const NODES: &[&str] = &[
    "MG-X365",
    "MG-Blackstone-Session",
    "MG-Blackstone-FakeNet",
    "MG-ViewTurbo",
    "MG-Shanlian",
    "MG-Fastup",
    "MG-Ninja",
    "Stock-SS",
    "Stock-AnyTLS",
    "Stock-Trojan",
    "Stock-VLESS-XHTTP",
];

#[tokio::test]
async fn private_profile_builds_without_dialing() {
    let bytes = include_bytes!(env!("CONCORD_MG_FIXTURE"));
    for android in [false, true] {
        let profile = load(
            bytes,
            &LoadOptions {
                capabilities: Capabilities::full(),
                platform: if android { Platform::Android } else { Platform::Linux },
                ..LoadOptions::default()
            },
        )
        .unwrap_or_else(|err| panic!("android={android}: {err}"));
        assert!(profile.quarantined.is_empty(), "{:?}", profile.quarantined);
        assert!(
            profile.refused_groups.is_empty(),
            "{:?}",
            profile.refused_groups
        );
        let warnings = profile.warnings();
        let diagnostics = warnings
            .iter()
            .map(|w| (w.code(), w.path()))
            .collect::<Vec<_>>();
        assert_eq!(diagnostics, [("proxy_option", "proxies[6]")]);
        assert_eq!(profile.proxies.len(), NODES.len());
        let ctx = BuildCtx::new(TrustStore::new(b"", Vec::new()), test_tasks());
        let group = profile
            .groups
            .iter()
            .find(|g| g.name == "Fixture-Select")
            .unwrap();
        assert_eq!(
            group.proxies.iter().map(String::as_str).collect::<Vec<_>>(),
            NODES.iter().copied().chain(["DIRECT"]).collect::<Vec<_>>()
        );
        for name in NODES {
            let proxy = profile.proxies.iter().find(|p| p.name == *name).unwrap();
            match (*name, &proxy.kind) {
                ("MG-X365", ProxyKind::X365(o)) => {
                    assert_eq!(o.uuid, "01234567-89ab-4cde-8123-456789abcdef");
                    assert!(o.legacy_vless);
                    assert!(matches!(
                        &o.transport,
                        concord_config::proxy::Transport::Xhttp(_)
                    ));
                }
                ("MG-Blackstone-Session" | "MG-Blackstone-FakeNet", ProxyKind::Blackstone(o)) => {
                    assert_eq!(o.session.len(), 136);
                }
                ("MG-ViewTurbo", ProxyKind::Ss(o)) => assert!(o.password.ends_with("#VT")),
                ("MG-Shanlian", ProxyKind::AnyTls(o)) => assert!(o.password.ends_with("#SL")),
                ("MG-Fastup", ProxyKind::Trojan(o)) => {
                    assert_eq!(o.password, "fixture-trojan-password");
                    assert_eq!(o.mpw, "fixture-mpw");
                    assert_eq!(proxy.smux.as_ref().unwrap().protocol, "h2mux");
                }
                ("MG-Ninja", ProxyKind::Ninja(o)) => {
                    assert!(o.tls.enabled && o.ws.is_none());
                    assert_eq!(o.tls.server_name, "fixture.invalid");
                    assert_eq!(o.node_password, "fixture-node-password");
                    let pass = o.pass.as_ref().unwrap();
                    assert_eq!(pass.padding_min, 8);
                    assert_eq!(pass.padding_random_max, 32);
                }
                ("Stock-SS", ProxyKind::Ss(o)) => assert_eq!(o.password, "fixture-password"),
                ("Stock-AnyTLS", ProxyKind::AnyTls(o)) => {
                    assert_eq!(o.password, "fixture-anytls-password")
                }
                ("Stock-Trojan", ProxyKind::Trojan(o)) => assert!(o.mpw.is_empty()),
                ("Stock-VLESS-XHTTP", ProxyKind::Vless(o)) => {
                    assert!(matches!(
                        &o.transport,
                        concord_config::proxy::Transport::Xhttp(_)
                    ));
                }
                _ => panic!("{name}: unexpected proxy type {}", proxy.kind.type_name()),
            }
            let outbound = build_outbound(proxy, &ctx)
                .unwrap_or_else(|err| panic!("android={android}, {name}: {err}"));
            assert_eq!(outbound.info().name.as_ref(), *name);
            if *name == "MG-X365" {
                assert_eq!(outbound.info().kind.wire_name(), "Vless");
            }
            if *name == "MG-Ninja" {
                assert!(
                    !outbound.info().udp,
                    "Ninja is TCP-only even with udp: true"
                );
            }
        }
    }
}
