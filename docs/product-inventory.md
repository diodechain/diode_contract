# Diode Product, Deployment & Smart Contract Inventory

> **Last audited:** 2026-12-26
> **Scope:** GitHub repositories, deployment URLs, VPS/server topology, released vs. `master` versions, smart contract bindings, and Moonbeam → Base migration status across all core Diode products.
> **Security note:** No private keys, API keys, passwords, or secret tokens are stored in this document.

---

## 1. System Architecture Overview

```mermaid
flowchart TB
    subgraph Chains["Blockchain Layer"]
        Base["Base Mainnet (8453)<br/>Active: Tickets, Fleets, NodeRegistry,<br/>BNS, Drive v161, UpgradeLedger, Bridge v3"]
        Oasis["Oasis Sapphire (23294)<br/>Active: ZTNA Registry v120, Drive/BNS v2"]
        L1["Diode L1 (15)<br/>Active: Native DIODE, BNS, Legacy Bridge"]
        Moonbeam["Moonbeam (1284)<br/>RETIRED / Frozen (block 16,796,699)"]
    end

    subgraph Infra["Relay, Gateway & Backend Layer"]
        Seeds["diode_node (v1.4.18 live on 6 seeds)<br/>eu1/eu2/us1/us2/as1/as2.prenet.diode.io"]
        LinkGW["diode.link Gateway (diode_client)<br/>45.79.224.174"]
        ShareGW["share.diode.link (diode_drive_gateway)<br/>154.12.242.89 / 154.53.54.101 / 66.94.117.144"]
        Updater["ddriveupdate.diode.link (update-server)<br/>Diode Web3 publish -> php-cgi"]
        Console["console.diode.io (console)<br/>45.33.83.139"]
        ZTNAAPI["ztna-dev-api / ztna-api (ztna_backend)<br/>23.239.21.50 (port 4040 logs)"]
        RegAPI["registrar-prod.diode.link:8008<br/>(referral_bot / referral_bot_api)<br/>45.79.82.167 [DOWN: 404]"]
        Monitor["monitor.testnet.diode.io (monitor-bot)<br/>172.105.17.101"]
    end

    subgraph Products["User-Facing Products & Websites"]
        DDrive["Diode Collab / dDrive<br/>v1.23.0 tagged (1.22.18 on sites)"]
        CLI["diode_client CLI<br/>v1.18.10 released (master: Base-ready)"]
        DiodeIO["diode.io (GitHub Pages)<br/>/network/ /vesting/ /ztna/ /prenet/ /status/"]
        CollabIO["collab.diode.io (GitHub Pages)<br/>Marketing + Stripe Checkout"]
        DiodeNet["diodenetwork.io<br/>(diodenetwork-dev-2025)"]
        ZTNAWeb["ztna.diode.io (CloudCannon)<br/>+ ztna-dev.diode.io (GH Pages)"]
        BGP["bandwidth_growth_program<br/>Payout webapp / scripts"]
    end

    Seeds --> Base
    Seeds --> L1
    Seeds --> Oasis
    Seeds -.->|"frozen / zero RPC"| Moonbeam

    DDrive --> Seeds
    DDrive --> Updater
    DDrive --> ShareGW
    DDrive --> Console
    DDrive --> Base
    DDrive --> L1
    DDrive --> Oasis

    CLI --> Seeds
    LinkGW --> Updater
    LinkGW --> DiodeNet
    ShareGW --> Base
    ShareGW --> L1
    ShareGW --> Oasis

    Updater -.->|"no Base support yet"| Moonbeam
    Updater --> L1
    Updater --> Oasis

    Console -.->|"PR #68 pending"| Moonbeam
    ZTNAWeb --> ZTNAAPI
    ZTNAWeb --> Oasis
    ZTNAAPI --> Oasis

    DiodeIO -.->|"network/vesting stuck"| Moonbeam
    DiodeIO --> Monitor
    DiodeNet -.->|"bridge/node stuck"| Moonbeam
    DiodeNet --> RegAPI
    RegAPI -.->|"hardcoded 1284"| Moonbeam
    BGP -.->|"Moonbeam 1284"| Moonbeam
    Monitor --> Base
    Monitor --> L1
    Monitor --> Oasis
```

---

## 2. Master Property Inventory (Items 1–10)

| # | Property | GitHub Repo(s) | Deployment URL(s) | VPS / Hosting | Released vs. `master` | Chain(s) Used | Status |
| - | --- | --- | --- | --- | --- | --- | --- |
| **1** | **Console** | [diodechain/console](https://github.com/diodechain/console) | `https://console.diode.io` (HTTP 200)<br/>`/webhooks/stripe`, `/rpc` | VPS `45.33.83.139` (SSH alias `console`, `/opt/console`, Elixir release + SQLite + CertMagex) | Tag `v1.0.0`; `master` @ `da68850` (2026-08-31); **Open PR #68** (`Migrate Console from Moonbeam to Base`, updated 2026-09-17) | **Moonbeam (`1284`)** on `master` (pins `diode_client_ex` `b2275ad0`, no `Base` shell) | **Blocked on Base cutover** |
| **2a** | **Node Rewards & Payouts** | [diodechain/bandwidth_growth_program](https://github.com/diodechain/bandwidth_growth_program) | Diode container manifest (`publish 8080 -> 80`) | Diode app hosting (`main.py` aiohttp webapp + Elixir `generate_transactions.exs`) | `master` @ `fa096ca` (2026-04-23), no releases | **Moonbeam (`1284`)** (`0x4341...3913`) | **Outdated (Moonbeam-only)** |
| **2b** | **Diode Network Portal** | [diodechain/diodenetwork-dev-2025](https://github.com/diodechain/diodenetwork-dev-2025) | `https://diodenetwork.io` (`/bandwidth`, `/token`, `/wallet`, `/network_map.html`, HTTP 200) | Served via `45.79.224.174` (`diode.link` gateway) | `main` @ `08a5e9b` (2026-07-06), no releases | **Moonbeam (`1284`)** + Diode L1 (`15`) + `registrar-prod.diode.link:8008` | **Outdated (Moonbeam-only)** |
| **2c** | **Network Dashboard** | [diodechain/website](https://github.com/diodechain/website) (`/network/`) | `https://diode.io/network/` (HTTP 200) | GitHub Pages (`185.199.108-111.153`) | Latest path commit `c74ed1a` (2026-08-02) | **Moonbeam (`1284`)** via dedicated archive WS + `dio_traffic(nodeid, 1284)` | **Outdated (Moonbeam-only)** |
| **3** | **Main Website** | [diodechain/website](https://github.com/diodechain/website)<br/>Staging: [website_dev_2026](https://github.com/diodechain/website_dev_2026) | `https://diode.io/` (HTTP 200) | GitHub Pages (`185.199.108-111.153`) | `master` @ `41d166c` (2026-12-21); Collab downloads at `1.22.18` (Apple Silicon default) | Marketing active; embedded Web3 apps mostly Moonbeam/legacy | **Active (Web3 sub-apps stale)** |
| **4** | **Collab Website** | [diodechain/diode_collab_website](https://github.com/diodechain/diode_collab_website)<br/>Staging: [diode_collab_website_dev](https://github.com/diodechain/diode_collab_website_dev) | `https://collab.diode.io/` (HTTP 200)<br/>`/pricing/`, `/checkout/` | GitHub Pages (`CNAME: diodechain.github.io`) | `master` @ `0b205c3` (2026-12-21); Collab downloads at `1.22.18` | None (Stripe Pricing Tables only; zero Web3/`UpgradeLedger` UI) | **Active marketing / No Plus Web3 UI** |
| **5** | **Update Server** | [diodechain/update-server](https://github.com/diodechain/update-server) | `https://ddriveupdate.diode.link` (HTTP 200, UP on monitor)<br/>`/stable`, `/zones`, `/publish_zone`, Stripe API | VPS `172.104.30.199` (Linode, SSH alias `update-server`, `/opt/update-server`), Diode Web3 publish (`ddriveupdate.diode`, `cgi.exs` -> `php-cgi`) | `master` @ `c1229a4` (2026-12-20); **Open PR #13** (`lapsed-subscription-billing-key`) | Diode L1 (`15`), Oasis (`23294`), **Moonbeam (`1284`)** — **no Base (`8453`)** | **Live / Missing Base support** |
| **6a** | **Registry API & Referral Bot** | [diodechain/referral_bot](https://github.com/diodechain/referral_bot)<br/>[diodechain/referral_bot_api](https://github.com/diodechain/referral_bot_api) | `https://registrar-prod.diode.link:8008` (`registrar.diode`, HTTP **404**)<br/>Staging: `registrar-staging.diode.link:8008` | VPS `45.79.82.167:21891` (`#diode-registrar`); dev `198.74.53.95`; `diode-referral-bot` SSH alias `213.199.48.30:45892` (**SSH unreachable** from workstation) | `referral_bot` @ `249065f` (2026-08-11); `referral_bot_api` @ `c5888ef` (2026-08-11) | Hardcoded **`chain_id = 1284` (Moonbeam)** in `node_scraper.py` | **DOWN (404 / monitor status `3`), Moonbeam-only, SSH unreachable** |
| **6b** | **Monitor Bot** | [diodechain/monitor-bot](https://github.com/diodechain/monitor-bot) | `https://monitor.testnet.diode.io` (HTTP 200)<br/>Also `monitor.prenet.diode.io` | VPS `172.105.17.101` (daemontools, `mix run --no-halt`, CertMagex) | `master` @ `e63aa35` (2026-12-26) | **Live server:** Base (`8453`), Diode L1 (`15`), Oasis (`23294`)<br/>**Git `watches.exs`:** still Moonbeam/GLMR | **Live & healthy (git config out of sync + secrets in `run`)** |
| **7** | **Diode Drive / Collab** | [diodechain/ddrive](https://github.com/diodechain/ddrive)<br/>[ddrive_android](https://github.com/diodechain/ddrive_android), [ddrive_ios](https://github.com/diodechain/ddrive_ios), [ddrive_flutter](https://github.com/diodechain/ddrive_flutter)<br/>[diode_drive_gateway](https://github.com/diodechain/diode_drive_gateway) | Installers: `download.diode.io` / GH Actions<br/>OTA: `ddriveupdate.diode.link`<br/>Shares: `https://share.diode.link` (HTTP 302 -> `diode.io`) | App peers: `198.58.120.67:21891` (`ddrive-bot`), `66.175.221.136:21891` (`ddrive-peer`)<br/>Share GW: `154.12.242.89`, `66.94.117.144` (DNS), `154.53.54.101` (remote/monitor) | `ddrive`: tag **`v1.23.0`** / `master` @ `109ad7e` (2026-12-26)<br/>`gateway`: `origin/master` @ `55d5e92` (2026-08-28) | Active: Base (`8453`), Diode L1 (`15`), Oasis (`23294`). Moonbeam retired + migration map embedded. | **Mostly Base-ready (see fleet & gateway gaps)** |
| **7b** | **Plus Staking / Upgrade Contract** | [diodechain/diode_contract](https://github.com/diodechain/diode_contract) (`UpgradeLedger.sol` v102) | Base Proxy `0x8c02bBFC24f5f7f4095D8e234263F9d35CbB7a1d`<br/>(Moonbeam legacy `0xc933776d...`) | On-chain Base (`8453`) | v102 live on Base (`0 DIODE` balance); wired in `ddrive` (`Model.ProfileBoost`, 10 DIODE/mo) | **Base (`8453`)** (DIODE `0x2bDC3e34...`) | **Deployed, unused (`0 DIODE`); payment ledger, NOT withdrawable staking** |
| **8a** | **ZTNA (Legacy Web UI)** | [diodechain/website](https://github.com/diodechain/website) (`/ztna/`) | `https://diode.io/ztna/` (HTTP 200) | GitHub Pages | Last commit `60ce9f7` (2025-10-21) | **Oasis Sapphire (`23294`)** — Registry `0xf90314E3...`, old v1 BNS `0xBC7a66a8...` | **Superseded / Legacy** |
| **8b** | **ZTNA (Active Stack)** | `diodestatic/ztna` (prod FE)<br/>[diodechain/ztna-dev](https://github.com/diodechain/ztna-dev) (dev FE)<br/>[diodechain/ztna_backend](https://github.com/diodechain/ztna_backend) (API)<br/>[diodechain/diode_contract](https://github.com/diodechain/diode_contract) | `https://ztna.diode.io/` (HTTP 200)<br/>`https://ztna-dev.diode.io/` (302 GH auth)<br/>`https://ztna-dev-api.diode.io` (404 root) | Prod FE: CloudCannon (`sites.cloudcannon.com`)<br/>Dev FE: GH Pages<br/>API VPS: `23.239.21.50` (`ztna-dev-api`), `ztna-api.diode.io` (port 4040 logs) | `ztna-dev` @ `b4ad1e7` (2026-04-01)<br/>`ztna_backend` @ `09e3553` (2026-02-27)<br/>Live Oasis Perimeter: **v806** (repo HEAD **v807**) | **Oasis Sapphire (`23294`)** (v807 sets default fleet to Base DevFleet) | **Live but misconfigured (prod FE -> dev API; v807 undeployed; v1 BNS)** |
| **9** | **Other Website Features** | [diodechain/website](https://github.com/diodechain/website), [token-vesting-ui](https://github.com/diodechain/token-vesting-ui) | `/network/#/bridge`, `/network/#/vault`, `/vesting/`, `/prenet/`, `/status/`, `/multisig/` | GitHub Pages | `token-vesting-ui` @ `171cfe5` (2025-04-05); `website/prenet` updated 2026-08-02 | Bridge/Vault/Vesting: **Moonbeam (`1284`)** / L1 (`15`). Explorer (`/prenet/`): L1, Base, Oasis, MB, ICP. | **Bridge/Vault/Vesting lack Base; Status OK; Multisig legacy** |
| **10a** | **`diode_client` & `diode.link` GW** | [diodechain/diode_client](https://github.com/diodechain/diode_client) | CLI downloads via GH Releases (`diode.io/download`)<br/>Gateway: `*.diode.link` | Gateway VPS `45.79.224.174` (`root@diode.link`)<br/>Exit nodes: `45.33.52.16`, `173.255.254.80` | **Released tag: `v1.18.10` (2026-09-05, pre-Base!)**<br/>`master` @ `a55cd60` (2026-12-22, PRs #316–#322 merged) | `master`: **Base (`8453`)** default tickets, Base DevFleet, Base BNS, L1 (`15`), Oasis (`23294`) | **`master` ready — needs release tag & GW upgrade** |
| **10b** | **`diode_client_ex` SDK** | [diodechain/diode_client_ex](https://github.com/diodechain/diode_client_ex) | Hex / GitHub git dependency | Consumed by `ddrive`, `diode_node`, `diode_drive_gateway`, `console`, `update-server`, `monitor-bot` | `mix.exs` `1.4.12`; **tags stuck at `v1.3.3`**; `master` @ `d1827d4` (2026-12-22) | Base (`8453`), Diode L1 (`15`), Oasis (`23294`) | **Active (fragmented across 5 pinned commits)** |
| **10c** | **`diode_node` (Relay Seeds)** | [diodechain/diode_node](https://github.com/diodechain/diode_node) | `eu1`/`eu2`/`us1`/`us2`/`as1`/`as2.prenet.diode.io` (`:41046`, `:8443`), Snap Store `diode-node` | 6 seed VPS (Linode + Contabo, `/opt/diode_node`) + `as3` + `staging.diode.io` | **Live on all 6 seeds: `v1.4.18`** (typo tag after `v2.4.17`); `main` @ `c4334f8` (2026-12-20) | **Base (`8453`)** settlement + `NodeRegistry`; L1 (`15`); Oasis (`23294`); Moonbeam frozen (0 RPC) | **Live & healthy on Base (fix tag typo + `update_all.sh` `eu2`)** |

> **Note:** Local directory `diode-exit-node` is untouched `mix new` boilerplate (0.1.0, no git repo). Exit-node/WireGuard NAT support now lives inside `diode_node` and `diode_client`.

---

## 3. VPS, Server & Hosting Inventory

| Role / Group | Hostname / Domain | IP / SSH Target | Provider / Hosting | Key Ports / Services |
| --- | --- | --- | --- | --- |
| **Seed Relay** | `eu1.prenet.diode.io` (`seed-beta.diode.io`) | `172.105.85.69` (`root@eu1.prenet.diode.io`) | Linode | `diode_node` v1.4.18 (`41046`, `8443`, `51055`, WireGuard) |
| **Seed Relay** | `eu2.prenet.diode.io` | `root@eu2.prenet.diode.io` | Contabo | `diode_node` v1.4.18 (note: omitted from `update_all.sh` loop) |
| **Seed Relay** | `us1.prenet.diode.io` | `root@us1.prenet.diode.io` | Linode | `diode_node` v1.4.18 |
| **Seed Relay** | `us2.prenet.diode.io` | `root@us2.prenet.diode.io` | Contabo | `diode_node` v1.4.18 |
| **Seed Relay** | `as1.prenet.diode.io` | `root@as1.prenet.diode.io` | Linode | `diode_node` v1.4.18 |
| **Seed Relay** | `as2.prenet.diode.io` | `root@as2.prenet.diode.io` | Contabo | `diode_node` v1.4.18 |
| **Seed Relay (extra)** | `as3.prenet.diode.io` | `root@as3.prenet.diode.io` | Unknown | Listed in `devops/servers.py` & `fabfile.exs`; not in `monitor-bot` |
| **Staging Relay** | `staging.diode.io` | `root@staging.diode.io` | Unknown | Diode Staging node (chain ID 13) |
| **Public Gateway** | `diode.link`, `*.diode.link`, `diodenetwork.io`, `ddriveupdate.diode.link` | `45.79.224.174` (`root@diode.link`) | Linode | `diode_client gateway` (TLS reverse proxy + ACME) |
| **Share Gateway 1** | `share.diode.link` (remote `gateway` / `gateway-dev`) | `154.53.54.101` (`root@154.53.54.101`) | Contabo | `diode_drive_gateway` (`/opt/diode_drive_gateway`, `/opt/share-dev`); monitored as `SSL share(1).diode.link` |
| **Share Gateway 2** | `share.diode.link` (remote `gateway2`) | `154.12.242.89` (`root@154.12.242.89`) | Contabo | `diode_drive_gateway`; in live DNS + `SSL share(2).diode.link` |
| **Share Gateway DNS** | `share.diode.link` (2nd A record) | `66.94.117.144` | Unknown | Live DNS A record + `production-debugging.md` (drift vs `154.53.54.101`) |
| **Console** | `console.diode.io` | `45.33.83.139` (SSH alias `console`) | Linode | `/opt/console` (Phoenix + SQLite + CertMagex, 80/443) |
| **Monitor Bot** | `monitor.testnet.diode.io` / `monitor.prenet.diode.io` | `172.105.17.101` | Linode | `monitor-bot` (daemontools, 443 status API, GeoIP, PostHog proxy, FCM/APNs, Telegram) |
| **Update Server** | `ddriveupdate.diode.link` / `ddriveupdate.diode` | `172.104.30.199` (`root@`, SSH alias `update-server`) | Linode | `/opt/update-server` (daemontools `cgi.exs` -> `php-cgi`, hourly dDrive packaging) |
| **Registrar Bot/API** | `registrar-prod.diode.link:8008` | `45.79.82.167:21891` (`diode-registrar`) | Linode | `referral_bot` + `referral_bot_api` (systemd; Web3 `0x226ea6f4...diode`). **SSH check 2026-12-26:** `:21891` and `:22` timed out; Web3 via `127.0.0.1:57861` SOCKSv5 connection refused. |
| **Registrar Dev** | `registrar-dev` | `198.74.53.95` (`diode-fake-referral-bot`) | Linode | Dev `referral_bot` (`/root/projects/referral_bot/`). **SSH check 2026-12-26:** `root@198.74.53.95` permission denied (`publickey,password`). |
| **Bots Box** | `diode-referral-bot` SSH alias | `213.199.48.30:45892` (`diode@`) | Contabo | Listed under `bots` in `devops/servers.py`. **SSH check 2026-12-26:** `:45892` refused; `:22` host key changed (reprovisioned/replaced). |
| **App Peers** | — | `198.58.120.67:21891` (`diode-ddrive-bot`)<br/>`66.175.221.136:21891` (`diode-ddrive-peer`) | Linode | Headless dDrive peers/bots |
| **Other Services** | — | `89.117.16.143:44172` (`diode-bbb`)<br/>`38.242.130.124:9485` (`diode-oncall`) | Contabo | BigBlueButton & on-call services (`devops/servers.py`) |
| **Exit Nodes** | US West proxies | `45.33.52.16` (primary)<br/>`173.255.254.80` (backup) | Linode | `diode-proxy-us-west` (comment notes missing Germany node) |
| **Dev Test Node** | — | `139.162.191.153` | Linode | Lite-node test box (`devops/servers.py`) |
| **ZTNA API (Dev)** | `ztna-dev-api.diode.io` | `23.239.21.50` (`root@`) | Linode | `ztna_backend` (`/opt/services/ztna-backend-api`, port `4040` logs) |
| **ZTNA API (Prod)** | `ztna-api.diode.io` | `root@ztna-api.diode.io` | Unknown | Target prod host in `ztna_backend` (not yet referenced by `ztna.diode.io`) |
| **Static Sites** | `diode.io`, `collab.diode.io`, `diode.foundation`, `ztna-dev.diode.io` | `185.199.108-111.153` | GitHub Pages | Static Jekyll builds |
| **ZTNA Prod FE** | `ztna.diode.io` | `sites.cloudcannon.com` | CloudCannon | Built from `diodestatic/ztna` (`main`) |

---

## 4. Smart Contract & Live On-Chain State Matrix (verified 2026-12-26)

| Contract | Base Mainnet (`8453`) | Oasis Sapphire (`23294`) | Diode L1 (`15`) | Moonbeam (`1284`, Retired) | Live Verified State (`2026-12-26`) |
| --- | --- | --- | --- | --- | --- |
| **Foundation** | `0x3F3CD5038e4ebDf9dDA2332b89520Ae408424006` (Safe 1-of-5) | `0xDA92764BB12E91010D132BcDd8e4a0270EE25fc9` | `0x1000000000000000000000000000000000000000` | `0x3d565Ec28595c1a0710ABCBd8C0F979d31E38704` | Base Safe active (nonce `19`) |
| **DIODE Token** | `0x2bDC3e3441Dd5540eA50920C158405Ccd5727De2` (v1) | — | Native DIODE | `0x434116a99619f2B465A137199C38c1Aab0353913` | Base active |
| **Bridge** | `0x988C891e92678e06bf0e7F01c9327208EE294a5c` (v3) | — | `0x2c303A315a1Ee4c377E28121BaF30146e229731b` | `0xA32a9eD71fBF22e6D197c13725Ad61958e9a4499` | Base v3 deployed; **no web UI yet** |
| **DiodeRegistry(Light)** | `0xfbfAF5BfF947869490C05d949c1BA5e260D6bd6E` (**v115**, impl `0x2Bb7fF61...`) | — | `0x5000000000000000000000000000000000000000` | `0xD78653669fd3df4dF8F3141Ffa53462121d117a4` (v114) | Base: **`Version=115`, `FleetArrayLength=0`, `balance=0 DIODE`** |
| **DiodeNodeRegistry** | `0xBC7a66a80E760dD0D84f6e39Df6cfD937C6c94F6` (**v104**) | — | — | `0xc4b466f63c0A31302Bc8A688A7c90e1199Bb6f84` (v104) | Base: **`version=104`, `getNodes=[]`** |
| **FleetContractFactory** | `0x458b0bd5e346F9C64D07cb275f134E25B310Aa3D` (v110, impl v400 `0x86f28283...`) | — | `0x3a887bee...` | `0xa21D0a54dFee3Ff4B9f82959C09B538863744839` | Base deployed |
| **DevFleet** | `0x5c6ED819886b77017baAf81ef0E7abEAcb17bD1D` (v110) | — | `0x6000000000000000000000000000000000000000` | `0x8aFe08d333f785C818199a5bdc7A52ac6Ffc492A` | Base deployed |
| **Collab Fleet** | **NOT DEPLOYED** (`0x0d3b95...` has no code on Base) | — | — | `0x0d3b95b38846Fa77997e3A56ff06aBDcd4D5d902` | **Missing on Base** (hardcoded in `ddrive` & `console`) |
| **UpgradeLedger (Plus)** | `0x8c02bBFC24f5f7f4095D8e234263F9d35CbB7a1d` (**v102**) | — | — | `0xc933776dA2F9FdC1E4531aD592A3fe5d0d964737` (v101) | Base: **`Version=102`, `balance=0 DIODE`** |
| **YieldVault** | **NOT DEPLOYED** | — | — | `0x475C7B4dec01F9F524D96Ad1baB8c06558118A97` | Moonbeam-only |
| **BNS** | `0x87C1D1304944a9EA16aF18CB777E3CeE0D3dACEa` (**v400**) | v1 `0xBC7a66a8...`<br/>v2 `0x6cbf1035...` (v320) | `0xaf60faa5cd840b724742f1af116168276112d6a6` | `0x8a093e3A83F63A00FFFC4729aa55482845a49294` | Base `Version=400` |
| **Drive / Member / Factory** | Factory v4 `0x1a36092d...`, Drive v161 `0x23233d9E...`, Member v124 `0x99553C9b...` | v2 Factory v4 `0x1E568739...`, Drive v160/159, Member v122 | Factory v2 `0x932ca256...`, Drive v159, Member v112 | Factory v2 `0xAf7De307...`, Drive v159 | Base active |
| **ZTNA Contracts** | — | Registry `0xf90314E3...` (**v120**)<br/>Perimeter `0x3907b90c...` (**v806**) | — | — | Live Oasis Perimeter is **v806** (**v807 not deployed**) |

---

## 5. Per-Property Status Review

1. **Console (`console.diode.io`):** Up (HTTP 200), but `master` is pinned to Moonbeam (`1284`) with an old `diode_client_ex` commit that lacks Base support. Open **PR #68** (`Migrate Console from Moonbeam to Base`) by `tuhalf` has been waiting since Sep 2026.
2. **Node Rewards & Dashboard:** All three UI/payout tools (`diode.io/network/`, `diodenetwork.io`, `bandwidth_growth_program`) are still Moonbeam-only. Even more critically, Base `DiodeRegistryLight` v115 has **0 fleets / 0 DIODE** and Base `DiodeNodeRegistry` v104 has **`[]` nodes**, so no Base rewards are accruing yet.
3. **Main Website (`diode.io`):** Marketing site and Collab downloads (`1.22.18`, Apple Silicon default) are actively maintained on GitHub Pages. Embedded Web3 apps (`/network/`, `/vesting/`, `/ztna/`, `/multisig/`) lag significantly behind the Base migration.
4. **Collab Website (`collab.diode.io`):** Actively maintained (weekly SEO posts + Stripe Pricing Tables). No Web3 or `UpgradeLedger` checkout/boost UX exists; `/checkout.html` 404s (live permalink is `/checkout/`). Download links are at `1.22.18` (behind `v1.23.0`).
5. **Update Server (`ddriveupdate.diode.link`):** Live and healthy on the monitor, with recent HTTP Range/streaming fixes merged (2026-12-20). However, `diode.lib.php` and `zones.lib.php` still have zero Base (`8453`) support (plus a newline typo in the OnFinality Moonbeam WS URL), blocking Base community zone validation and Base Drive-to-zone mapping for Stripe.
6. **Registry API & Bots:**
   - `registrar-prod.diode.link:8008` (`referral_bot` / `referral_bot_api`) is **DOWN** on the live monitor (`status = 3`, HTTP `404`), and `node_scraper.py` hardcodes Moonbeam (`chain_id = 1284`).
   - `monitor-bot` is live and accurately checking Base/L1/Oasis blocks + Base ETH & Oasis ROSE node balances across 29 monitors, **but** committed `watches.exs` in git is out of sync (still Moonbeam/GLMR) and `run` commits live credentials.
7. **Diode Drive / Collab (`ddrive` & `diode_drive_gateway`):** `ddrive` (`v1.23.0`) is actively shipping and mostly Base-ready (embedded Moonbeam→Base zone migration map, Base `UpgradeLedger` Profile Boost). Remaining blockers: hardcoded Collab Fleet `0x0d3b95...` has **no code on Base**, signup still defaults to Diode L1 (`15`), and `diode_drive_gateway` (`origin/master` @ `55d5e92`) supports Base/Sapphire BNS shares but pins an older `diode_client_ex` (`127b8f8b`, pre-Base DevFleet) with DNS/IP drift (`66.94.117.144` vs `154.53.54.101`).
8. **Plus Staking / Upgrade Contract (`UpgradeLedger` v102):** Deployed on Base (`0x8c02bBFC...`) and wired in `ddrive` (`Model.ProfileBoost`, 10 DIODE/month), currently unused (`0 DIODE`). **Product distinction:** `UpgradeLedger` is a **one-way payment ledger** (`Withdraw` is `onlyOwner`), *not* a user-withdrawable staking/lock contract. `YieldVault` (lock + 15% yield) exists only on Moonbeam.
9. **ZTNA (`diode.io/ztna/` & `ztna.diode.io`):** `diode.io/ztna/` is superseded and still up. `ztna.diode.io` (CloudCannon) is live on Oasis Sapphire (`23294`), but `_config.yml` points `prod.api_base_url` to **`https://ztna-dev-api.diode.io`** with all feature flags `false`; both frontends still use old Oasis v1 BNS (`0xBC7a66a8...`) instead of v2 (`0x6cbf1035...`); live Oasis `ZTNAPerimeterContract` is **v806** (v807 with Base DevFleet default is not yet deployed); and `ztna_backend` commits `.env.ztna-dev-api.diode.io` with a private key & API key.
10. **Other Website Features:**
    - **Bridge** (`diode.io/network/#/bridge`, `diodenetwork.io/token`): Moonbeam-only (`1284`); no Base Bridge v3 UI.
    - **Staking / YieldVault** (`diode.io/network/#/vault`): Moonbeam-only; not deployed on Base.
    - **Vesting** (`diode.io/vesting/`): Diode L1 + Moonbeam (`/m1/:addr`) only; no Base route.
    - **Explorer** (`diode.io/prenet/`): Has `#/base` & `#/bdns`; minor bug (`base.vue` warns red `< 100 ETH` copied from GLMR; `oasis.vue` uses old explorer URL).
    - **Status** (`diode.io/status/`): Working against `monitor.testnet.diode.io`.
    - **Multisig** (`diode.io/multisig/`): Legacy Gnosis MultiSig UI; superseded by Safe.global on Base.
11. **`diode_client`, `diode_client_ex` & `diode_node`:**
    - `diode_node` is live on all 6 seed nodes as `v1.4.18` (Base settlement + zero Moonbeam RPCs). Minor hygiene: `v1.4.18` tag typo (should be `v2.4.18`) and `deployment/update_all.sh` omits `eu2`.
    - `diode_client` `master` (`a55cd60`) is Base-ready (PRs #316–#322 merged), but the latest published release is still **`v1.18.10` (2026-09-05, pre-Base)**.
    - `diode_client_ex` tags stopped at `v1.3.3` while `mix.exs` is `1.4.12` and downstream repos pin 5 different git commits.

---

## 6. Additional Ecosystem Repositories (in `..`)

| Repo | Local Path / Remote | Latest Activity | Role & Status |
| --- | --- | --- | --- |
| [diodechain/moonbeam_end_of_life](https://github.com/diodechain/moonbeam_end_of_life) | `../moonbeam_end_of_life` | `18ebbec` (2026-10-18) | Moonbeam EOL snapshot archive (block `16572459`), zone export/restore, and phased Base token migration engine (`scripts/migration/credit.py`). See §7. |
| [diodechain/diode_vpn_android](https://github.com/diodechain/diode_vpn_android) | `../DiodeVPN` | `e75eac8` (2026-08-31) | Android WireGuard VPN client (Google Play subscription + TicketV2). **Still Moonbeam-only:** `NetworkConfig.kt` hardcodes `MOONBEAM_CHAIN_ID = 1284L`, `https://rpc.api.moonbeam.network`, `DIODE_DEVELOPER_FLEET_HEX = 6000…0000`, and VPN fleet `0xd5b1221fce90049fbfc917f28b8996a07fdfdea7`. |
| [diodechain/ios-mac-vpn-app](https://github.com/diodechain/ios-mac-vpn-app) | `../ios-mac-app` | `5fd704d` (2026-09-01) | iOS/macOS WireGuard VPN app (ProtonVPN port to Diode Network). |
| [diodechain/dcon](https://github.com/diodechain/dcon) | `../dcon` | `40d27e9` (2026-05-18) | Go CLI for `console.diode.io` JSON-RPC API (`dck_…` keys). |
| [diodechain/diode_server](https://github.com/diodechain/diode_server) | `../diode_server` (`diode_server_ex`) | `9fd4f70` (2026-07-17) | Diode L1 blockchain node / miner (`v1.0.6` latest GH release). |
| [diodechain/ddrive_android](https://github.com/diodechain/ddrive_android) | `../diode-drive-android` | `7c9fb8bf` (`v1.23.0`, 2026-12-26) | Diode Collab Android wrapper. |
| [diodechain/ddrive_ios](https://github.com/diodechain/ddrive_ios) | `../ddrive_ios` | `b388571` local / `2026-12-15` GH | Diode Collab iOS wrapper. |
| **Shared Libraries** | `../icp_agent`, `../candid`, `../globals`, `../network_monitor`, `../libsecp256k1`, `../openssl`, `../esqlite`, `../deoxysii`, `../plug_crypto`, `../erlang-keccakf1600`, `../leb128`, `../otp` | Active (2024–2026) | Core Erlang/Elixir/C/ICP dependencies shared across `ddrive`, `diode_node`, `diode_client_ex`, and `console`. |
| **Ops & Access** | `../devops`, `../devops-sops` | 2024-08 / 2022-10 | Legacy Fabric server inventory (`servers.py`) and SSH configs (outdated; missing `console`, `update-server`, `ztna-api`, `ztna-dev-api`). |

---

## 7. Moonbeam → Base Migration & Stake Migration Status (`moonbeam_end_of_life`)

Source: `../moonbeam_end_of_life/findings-token-migration-design.md` (snapshot block **16572459**, Moonbeam DIODE `0x434116a9…3913` → Base DIODE `0x2bDC3e34…7De2`).

- **Already credited on Base:** **`10,357,518.83 / 10,404,696.50` DIODE (99.55%)** across Phases `1`, `2.1`, `2.2`, `2.4`, `2.5`, and `2.6` (Foundation Safe nonce reached `18` after Phase 2.6).
- **Remaining:** **`47,177.68` DIODE** across Phases `2.7`–`2.10` (+ skipped Phase `2.3` `10.95` DIODE).

| Phase | Bucket | Holders | DIODE | Status |
| --- | --- | ---: | ---: | --- |
| 1 | EOA wallets | 744 | 156,964.12 | **Done** (2026-10-03) |
| 2.1 | Foundation multisig | 1 | 5,224,340.62 | **Done** (2026-10-07) |
| 2.2 | Diode-held contracts (`YieldVault` reserve, IBTC multisig, token proxy) | 3 | 151,410.88 | **Done** (2026-10-17) |
| 2.3 | Gnosis Safes (third-party) | 2 | 10.95 | Skipped (2026-10-08) |
| 2.4 | `DriveMember` identities | 27 | 9,368.56 | **Done** (2026-10-08) |
| 2.5 | OZ `TokenVesting` | 36 | 99,864.29 | **Done** (2026-10-18) |
| 2.6 | `YieldVault` vestings | 55 | 4,715,570.35 | **Done** (2026-10-18) |
| **2.7** | **Fleet stakes (`DiodeRegistryLight`)** | 1 holder, 44 fleets | **14,089.56** | **Not started** |
| **2.8** | **Node stakes (`DiodeNodeRegistry`)** | 1 holder, 243 nodes | **9,067.98** | **Not started** |
| 2.9 | DEX LP pairs (WGLMR / xcUSDT / xcUSDC) | 3 pools | 23,406.96 | Not started |
| 2.10 | Other unclassified contracts | 7 | 602.22 | Not started |

### Critical Prerequisite Before Running Any Migration Script
On 2026-12-20, the Base Foundation Safe (nonce `18 → 19`) upgraded `DiodeRegistryLight` to **v115** via tx `0x417348e7bc8743aca28d252429fa77bf10f56cda6f612f0ad4ca106434621590`. That execution must be appended as `tx=0x417348e7bc8743aca28d252429fa77bf10f56cda6f612f0ad4ca106434621590` to `../moonbeam_end_of_life/migration/safe-external.log` or `scripts/migration/credit.py`'s Safe nonce balance check will halt before sending.

### Phase 2.7 — Fleet Stakes (`14,089.56` DIODE)
- `export-diode-registry-light-fleets.csv`: **44 fleets**, `sum(Held) = 14,066.6899 DIODE` (all in `CurrentBalance`, `0` withdraw requests).
- Remainder vs. registry balance (`14,089.56`): **`22.8701 DIODE`** (`foundationWithdrawableBalance` + unclaimed `relayRewards`).
- Only **2 fleets** were active in epoch `688`: Collab Fleet (`0x0d3b95…`, `4,500 DIODE`) and DevFleet (`0x8aFe08…`, `1,077.1299 DIODE`). The other 42 fleets (`8,489.56 DIODE`) had `CurrentEpoch = 0, Score = 0`.
- **Contract capability:** Base `DiodeRegistryLight.ContractStake(IFleetContract, uint256)` is **permissionless** — no contract upgrade is required.
- **Required work:** (1) Stake `1,077.1299 DIODE` into existing Base DevFleet `0x5c6ED819…`; (2) deploy a Base Collab Fleet contract and stake `4,500 DIODE` (and update `ddrive`/`console`); (3) export Moonbeam `owner()`/`operator()`/`accountant()` for the 42 other fleets and cross-check Console DB to either re-stake active Console fleets or credit dormant fleets to their owners; (4) reconcile the `22.8701 DIODE` remainder (Foundation share vs. relay rewards).

### Phase 2.8 — Node Stakes (`9,067.97972` DIODE)
- `export-diode-node-registry-stakes.csv`: **243 nodes**, `sum(Stake) = 9,067.97972 DIODE` (`0.00000` diff vs. snapshot balance).
- **`52` nodes** have a non-zero `Accountant`; **`191` nodes** have `Accountant = 0x0` (including the 6 Diode seed nodes at `10 DIODE` each).
- **Contract constraint:** `DiodeNodeRegistry` v104 ([DiodeNodeRegistry.sol](../contracts/DiodeNodeRegistry.sol#L54-L56)) enforces `require(msg.sender == _nodeAddress, "Only the node itself can register")`. The Foundation Safe **cannot** re-stake on behalf of the 243 nodes without upgrading `DiodeNodeRegistry`.
- **Two options:**
  - **Option A — Upgrade `DiodeNodeRegistry` to v105** with an `onlyFoundation` batch migration function (`migrateNodes`) to restore all 243 stakes directly on Base (preserving Kademlia `getNodesAbove(1 DIODE)` discovery immediately).
  - **Option B — Credit directly** (same pattern as Phases 2.5–2.6): mint to `Accountant` (52 nodes) / `NodeAddress` (191 nodes) on Base, and have Foundation re-stake the 6 seed nodes + let operators re-stake voluntarily.

### Phase 2.9, Phase 2.10 & Snapshot Block
- **Phase 2.9 (`23,406.96` DIODE across 3 DEX LP pools):** Needs LP holder + reserve export at snapshot block before deciding pro-rata LP credit vs. Foundation.
- **Phase 2.10 (`602.22` DIODE across 7 contracts):** Includes `0xc933776d…` (`65.14 DIODE`), which matches **Moonbeam `UpgradeLedger` v101** in `deployments/moonbeam.md`. Remaining 6 contracts (Disrupt NFT `20`, two contracts owned by `0x2bF67Dd7…` totaling `500`, opaque `17.08`, and two dust balances `< 0.01`) need recipient/dust decisions.
- **Open snapshot decision:** `info.txt` lists block `16676897`, whereas all exports and Phases `1`–`2.6` used block **`16572459`** (6 holders differ between the two blocks).

---

## 8. Actionable TODO List

The working prioritized checklist is maintained in the local (non-committed) `TODO.md` at the root of this repository.
