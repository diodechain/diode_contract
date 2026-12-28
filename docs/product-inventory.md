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
        Seeds["diode_node (v2.4.18-27-gbdd15e2 on 6 seeds)<br/>eu1/eu2/us1/us2/as1/as2.prenet.diode.io"]
        LinkGW["diode.link Gateway (diode_client v1.18.12)<br/>45.79.224.174"]
        ShareGW["share.diode.link (diode_drive_gateway)<br/>154.12.242.89 + 154.53.54.101 / 66.94.117.144"]
        Updater["ddriveupdate.diode.link (update-server)<br/>Diode Web3 publish -> php-cgi"]
        Console["console.diode.io (console)<br/>45.33.83.139"]
        ZTNAAPI["ztna-dev-api / ztna-api (ztna_backend)<br/>23.239.21.50 (port 4040 logs)"]
        RegAPI["registrar-prod.diode.link:8008<br/>(referral_bot / referral_bot_api)<br/>45.79.82.167 [DOWN: 404]"]
        Monitor["monitor.testnet.diode.io (monitor-bot)<br/>172.105.17.101"]
    end

    subgraph Products["User-Facing Products & Websites"]
        DDrive["Diode Collab / dDrive<br/>v1.23.0 tagged (1.22.18 on sites)"]
        CLI["diode_client CLI<br/>v1.18.12 published (Base default)"]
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

    Updater --> Base
    Updater --> L1
    Updater --> Oasis

    Console --> Base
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
| **1** | **Console** | [diodechain/console](https://github.com/diodechain/console) | `https://console.diode.io` (HTTP 200)<br/>`/global-dashboard`, `/webhooks/stripe`, `/api/v1/rpc` | VPS `45.33.83.139` (SSH alias `console`, `/opt/console`, Elixir release `1.0.140` + SQLite + CertMagex) | **`master` @ `90dbcbe`** (PR #68 merged + `registry_stake_wei` decimal fix; live `1.0.140`) | **Base (`8453`) active** (`0x136f171c…1577` cut over, `EndEpoch` → `693`); Moonbeam frozen read-only | **Live on Base (`/global-dashboard` verified on Epoch `692`)** |
| **2a** | **Node Rewards & Payouts** | [diodechain/bandwidth_growth_program](https://github.com/diodechain/bandwidth_growth_program) | Diode container manifest (`publish 8080 -> 80`) | Diode app hosting (`main.py` aiohttp webapp + Elixir `generate_transactions.exs`) | `master` @ `fa096ca` (2026-04-23), no releases | **Moonbeam (`1284`)** (`0x4341...3913`) | **Outdated (Moonbeam-only)** |
| **2b** | **Diode Network Portal** | [diodechain/diodenetwork-dev-2025](https://github.com/diodechain/diodenetwork-dev-2025)<br/>Prod: [diocomweb/diodenetwork](https://github.com/diocomweb/diodenetwork) | `https://diodenetwork.io` (`/bandwidth`, `/token`, `/wallet`, `/network_map.html`, HTTP 200)<br/>Dev: `https://diodechain.github.io/diodenetwork-dev-2025/` | Live: `45.79.224.174` (`diode.link` gateway) → BNS `diodenetwork` (`0x4cd9e222…`, external Werkzeug/Python host)<br/>Upstream GH Pages: `diocomweb/diodenetwork` | **`main` @ `786e267`** (PRs `#1` + `#2` merged & live on GH Pages 2026-12-28)<br/>Upstream PR: **`diocomweb/diodenetwork#9`** open | **Base (`8453`)** + Diode L1 (`15`) (`SlotMarket` Disrupt NFT still Moonbeam — not on Base); `registrar-prod.diode.link:8008` | **Dev live on Base (bridge deactivated); merge `diocomweb/diodenetwork#9` & republish `0x4cd9e222…` host** |
| **2c** | **Network Dashboard** | [diodechain/website](https://github.com/diodechain/website) (`/network/`) | `https://diode.io/network/` (HTTP 200) | GitHub Pages (`185.199.108-111.153`) | **`master` @ `aca9d5c`** (PRs `#28` + `#29` merged & live 2026-12-28) | **Base (`8453`)** via `https://mainnet.base.org` + `dio_traffic(nodeid, 8453)` | **Live on Base (`YieldVault` & L1↔Base bridge retired)** |
| **3** | **Main Website** | [diodechain/website](https://github.com/diodechain/website)<br/>Staging: [website_dev_2026](https://github.com/diodechain/website_dev_2026) | `https://diode.io/` (HTTP 200) | GitHub Pages (`185.199.108-111.153`) | **`master` @ `aca9d5c`** (PRs `#27`, `#28`, `#29` live 2026-12-28); Collab downloads at `1.22.18` | **Base (`8453`)** (`/network/`, `/vesting/#/b1`), Oasis v2 (`/ztna/`) | **Live (GH Pages `aca9d5c` built & verified)** |
| **4** | **Collab Website** | [diodechain/diode_collab_website](https://github.com/diodechain/diode_collab_website)<br/>Staging: [diode_collab_website_dev](https://github.com/diodechain/diode_collab_website_dev) | `https://collab.diode.io/` (HTTP 200)<br/>`/pricing/`, `/checkout/` | GitHub Pages (`CNAME: diodechain.github.io`) | `master` @ `0b205c3` (2026-12-21); Collab downloads at `1.22.18` | None (Stripe Pricing Tables only; zero Web3/`UpgradeLedger` UI) | **Active marketing / No Plus Web3 UI** |
| **5** | **Update Server** | [diodechain/update-server](https://github.com/diodechain/update-server) | `https://ddriveupdate.diode.link` (HTTP 200, UP on monitor)<br/>`/stable`, `/zones`, `/publish_zone`, Stripe API | VPS `172.104.30.199` (Linode, SSH alias `update-server`, `/opt/update-server`), Diode Web3 publish (`ddriveupdate.diode`, `cgi.exs` -> `php-cgi`) | **`master` @ `ccb59dc`** (PR #15 + PR #17 `diode_client_ex` `d1827d4`, live 2026-12-26); **Open PR #13** | **Base (`8453`)** (RPC, DriveFactory, tickets/DevFleet), L1 (`15`), Oasis (`23294`), Moonbeam (`1284` legacy) | **Live on Base (`ddriveupdate.diode` & HTTP verified)** |
| **6a** | **Registry API & Referral Bot** | [diodechain/referral_bot](https://github.com/diodechain/referral_bot)<br/>[diodechain/referral_bot_api](https://github.com/diodechain/referral_bot_api) | `https://registrar-prod.diode.link:8008` (`registrar.diode`, HTTP **404**)<br/>Staging: `registrar-staging.diode.link:8008` | VPS `45.79.82.167:21891` (`#diode-registrar`); dev `198.74.53.95`; `diode-referral-bot` SSH alias `213.199.48.30:45892` (**SSH unreachable** from workstation) | `referral_bot` @ `249065f` (2026-08-11); `referral_bot_api` @ `c5888ef` (2026-08-11) | Hardcoded **`chain_id = 1284` (Moonbeam)** in `node_scraper.py` | **DOWN (404 / monitor status `3`), Moonbeam-only, SSH unreachable** |
| **6b** | **Monitor Bot** | [diodechain/monitor-bot](https://github.com/diodechain/monitor-bot) | `https://monitor.testnet.diode.io` (HTTP 200)<br/>Also `monitor.prenet.diode.io` | VPS `172.105.17.101` (daemontools, `mix run --no-halt`, CertMagex) | `master` @ `e63aa35` (2026-12-26) | Base (`8453`), Diode L1 (`15`), Oasis (`23294`) | **Live & healthy** |
| **7** | **Diode Drive / Collab** | [diodechain/ddrive](https://github.com/diodechain/ddrive)<br/>[ddrive_android](https://github.com/diodechain/ddrive_android), [ddrive_ios](https://github.com/diodechain/ddrive_ios), [ddrive_flutter](https://github.com/diodechain/ddrive_flutter) | Installers: `download.diode.io` / GH Actions<br/>OTA: `ddriveupdate.diode.link` | App peers: `198.58.120.67:21891` (`ddrive-bot`), `66.175.221.136:21891` (`ddrive-peer`) | Tag **`v1.23.0`**; **`ddrive#4348` merged** (Base Collab Fleet, needs OTA) | Active: Base (`8453`), Diode L1 (`15`), Oasis (`23294`). Moonbeam retired + migration map embedded. | **Base-ready (needs OTA for `#4348`)** |
| **7b** | **Plus Staking / Upgrade Contract** | [diodechain/diode_contract](https://github.com/diodechain/diode_contract) (`UpgradeLedger.sol` v102) | Base Proxy `0x8c02bBFC24f5f7f4095D8e234263F9d35CbB7a1d`<br/>(Moonbeam legacy `0xc933776d...`) | On-chain Base (`8453`) | v102 live on Base (`0 DIODE` balance); wired in `ddrive` (`Model.ProfileBoost`, 10 DIODE/mo) | **Base (`8453`)** (DIODE `0x2bDC3e34...`) | **Deployed, unused (`0 DIODE`); payment ledger, NOT withdrawable staking** |
| **7c** | **Diode Drive Gateway** | [diodechain/diode_drive_gateway](https://github.com/diodechain/diode_drive_gateway) | `https://share.diode.link` (HTTP 302 → `diode.io`)<br/>`https://share-dev.diode.link` | Contabo VPS 1: `154.53.54.101` + `66.94.117.144` (dual-IP `eth0`, SSH `share`, remotes `gateway` + `gateway-dev`)<br/>Contabo VPS 2: `154.12.242.89` (SSH `share2`, remote `gateway2`) | **Live `master` @ `7bb067c`** (PR `#29` + `diode_client_ex` `aca533e` PR `#40` deployed to all 3 targets, 2026-12-28) | **Base (`8453`)** tickets/DevFleet (`0x5c6e…bd1d`) + BNS; L1 (`15`); Oasis (`23294`); Moonbeam removed (`nil`-shell guard) | **Live on Base (`aca533e`, 6/6 MD5 verified, logrotate + TTL/LRU active)** |
| **8a** | **ZTNA (Permissionless Web UI)** | [diodechain/website](https://github.com/diodechain/website) (`/ztna/`) | `https://diode.io/ztna/` (HTTP 200) | GitHub Pages | **`master` @ `aca9d5c`** (PR `#27` live 2026-12-28) | **Oasis Sapphire (`23294`)** — Registry `0xf90314E3...`, **v2 BNS `0x6cbf1035...`** | **Live (independent permissionless product; BNS v2 verified)** |
| **8b** | **ZTNA (Managed Stack)** | `diodestatic/ztna` (prod FE, **no access / 404**)<br/>[diodechain/ztna-dev](https://github.com/diodechain/ztna-dev) (dev FE)<br/>[diodechain/ztna_backend](https://github.com/diodechain/ztna_backend) (API)<br/>[diodechain/diode_contract](https://github.com/diodechain/diode_contract) | `https://ztna.diode.io/` (HTTP 200, stale)<br/>`https://ztna-dev.diode.io/` (302 GH auth)<br/>`https://ztna-dev-api.diode.io`<br/>`https://ztna-api.diode.io` | Prod FE: CloudCannon (`sites.cloudcannon.com`)<br/>Dev FE: GH Pages (private)<br/>API VPS: `23.239.21.50` (`ztna-dev-api`), `45.33.63.196` (`ztna-api`) (port 4040 logs) | `ztna-dev` **`main` @ `1209975`** (PR `#149` merged & GH Pages built)<br/>`ztna_backend` **`master` @ `1f33a35`** (PR `#15` merged & live on both hosts)<br/>Live Oasis Perimeter: **v807** (`0xc33eD24f…4D0fa`) | **Oasis Sapphire (`23294`)** (v807 default fleet = Base DevFleet `0x5c6E…bD1D`, BNS v2 `0x6cbf1035...`) | **Backend & v807 live; `ztna.diode.io` blocked on `diodestatic/ztna` access (still serving `ztna-dev-api` & old BNS)** |
| **9** | **Other Website Features** | [diodechain/website](https://github.com/diodechain/website), [token-vesting-ui](https://github.com/diodechain/token-vesting-ui) | `/vesting/`, `/prenet/`, `/status/`, `/multisig/` | GitHub Pages | `token-vesting-ui` **`master` @ `501e05a`** (PR `#1`); `website` **`master` @ `aca9d5c`** (PRs `#28` + `#29` live) | **L1↔Base bridge permanently deactivated**; Vesting: L1 + Base (`/b1/:addr`) + MB (`/m1/:addr`); `YieldVault` **retired** | **Vesting Base UI live (`main.f57988a4.chunk.js`); Bridge & YieldVault retired; Status OK; Multisig legacy** |
| **10a** | **`diode_client` & `diode.link` GW** | [diodechain/diode_client](https://github.com/diodechain/diode_client) | CLI downloads via GH Releases (`diode.io/download`)<br/>Gateway: `*.diode.link` | Gateway VPS `45.79.224.174` (`root@diode.link`, Ubuntu 18.04 glibc `2.27`)<br/>Exit nodes: `45.33.52.16`, `173.255.254.80` | **Published `v1.18.12`** (`fa39c30`, 2026-12-26, Latest; includes PR #323 fast macOS cross-compile & PR #324)<br/>**Live GW: `v1.18.12`** (Base DevFleet in DB) | **Base (`8453`)** default tickets, Base DevFleet, Base BNS, L1 (`15`), Oasis (`23294`); frozen Moonbeam (`1284`/`689`) cacheable | **Live & published (`v1.18.12`)** |
| **10b** | **`diode_client_ex` SDK** | [diodechain/diode_client_ex](https://github.com/diodechain/diode_client_ex) | Hex / GitHub git dependency | Consumed by `ddrive`, `diode_node`, `diode_drive_gateway`, `console`, `update-server`, `monitor-bot` | `mix.exs` `1.4.12`; **tags stuck at `v1.3.3`**; `master` @ `d1827d4` (2026-12-22) | Base (`8453`), Diode L1 (`15`), Oasis (`23294`) | **Active (fragmented across 5 pinned commits)** |
| **10c** | **`diode_node` (Relay Seeds)** | [diodechain/diode_node](https://github.com/diodechain/diode_node) | `eu1`/`eu2`/`us1`/`us2`/`as1`/`as2.prenet.diode.io` (`:41046`, `:8443`), Snap Store `diode-node` | 6 seed VPS (Linode + Contabo, `/opt/diode_node`) + `as3` + `staging.diode.io` | **Live on all 6 seeds: `v2.4.18-27-gbdd15e2`** (PRs `#44`–`#52` merged & validated, 2026-12-27) | **Base (`8453`)** settlement + `NodeRegistry`; L1 (`15`); Oasis (`23294`); Moonbeam frozen (0 RPC) | **Live & healthy (`dio_traffic([8453])` 30/30 & `[1284]` 6/6 HTTP 200)** |

> **Note:** Local directory `diode-exit-node` is untouched `mix new` boilerplate (0.1.0, no git repo). Exit-node/WireGuard NAT support now lives inside `diode_node` and `diode_client`.

---

## 3. VPS, Server & Hosting Inventory

| Role / Group | Hostname / Domain | IP / SSH Target | Provider / Hosting | Key Ports / Services |
| --- | --- | --- | --- | --- |
| **Seed Relay** | `eu1.prenet.diode.io` (`seed-beta.diode.io`) | `172.105.85.69` (`root@eu1.prenet.diode.io`) | Linode | `diode_node` `v2.4.18-27-gbdd15e2` (`41046`, `8443`, `51055`, WireGuard) |
| **Seed Relay** | `eu2.prenet.diode.io` | `root@eu2.prenet.diode.io` | Contabo | `diode_node` `v2.4.18-27-gbdd15e2` (note: omitted from `update_all.sh` loop) |
| **Seed Relay** | `us1.prenet.diode.io` | `root@us1.prenet.diode.io` | Linode | `diode_node` `v2.4.18-27-gbdd15e2` |
| **Seed Relay** | `us2.prenet.diode.io` | `root@us2.prenet.diode.io` | Contabo | `diode_node` `v2.4.18-27-gbdd15e2` |
| **Seed Relay** | `as1.prenet.diode.io` | `root@as1.prenet.diode.io` | Linode | `diode_node` `v2.4.18-27-gbdd15e2` |
| **Seed Relay** | `as2.prenet.diode.io` | `root@as2.prenet.diode.io` | Contabo | `diode_node` `v2.4.18-27-gbdd15e2` |
| **Seed Relay (extra)** | `as3.prenet.diode.io` | `root@as3.prenet.diode.io` | Unknown | Listed in `devops/servers.py` & `fabfile.exs`; not in `monitor-bot` |
| **Staging Relay** | `staging.diode.io` | `root@staging.diode.io` | Unknown | Diode Staging node (chain ID 13) |
| **Public Gateway** | `diode.link`, `*.diode.link`, `diodenetwork.io`, `ddriveupdate.diode.link` | `45.79.224.174` (`root@diode.link`) | Linode | `diode_client gateway` (TLS reverse proxy + ACME) |
| **Share Gateway 1** | `share.diode.link` (SSH `share`, remotes `gateway` / `gateway-dev`) | `154.53.54.101` & `66.94.117.144` (dual-IP `eth0`, same VPS) | Contabo | `diode_drive_gateway` (`/opt/diode_drive_gateway`, `/opt/share-dev`, both on `7bb067c`); logrotate + TTL/LRU active (`16G` disk used); DNS A record uses `66.94.117.144`, monitored as `SSL share(1).diode.link` |
| **Share Gateway 2** | `share.diode.link` (SSH `share2`, remote `gateway2`) | `154.12.242.89` (`root@154.12.242.89`) | Contabo | `diode_drive_gateway` (`/opt/diode_drive_gateway` on `7bb067c`); logrotate + TTL/LRU active (`11G` disk used); in live DNS + `SSL share(2).diode.link` |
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
| **ZTNA API (Dev)** | `ztna-dev-api.diode.io` | `23.239.21.50` (`root@`) | Linode | `ztna_backend` `1f33a35` (`diode_client` `aca533e`, `/opt/services/ztna-backend-api`, 7/7 migrations, 9 `api_keys`, port `4040` logs) |
| **ZTNA API (Prod)** | `ztna-api.diode.io` | `45.33.63.196` (`root@ztna-api.diode.io`) | Linode | `ztna_backend` `1f33a35` (`diode_client` `aca533e`, `/opt/services/ztna-backend-api`, 7/7 migrations, 3 `api_keys`, port `4040` logs) |
| **Static Sites** | `diode.io`, `collab.diode.io`, `diode.foundation`, `ztna-dev.diode.io` | `185.199.108-111.153` | GitHub Pages | Static Jekyll builds |
| **ZTNA Prod FE** | `ztna.diode.io` | `sites.cloudcannon.com` | CloudCannon | Built from `diodestatic/ztna` (`main`) |

---

## 4. Smart Contract & Live On-Chain State Matrix (verified 2026-12-26)

| Contract | Base Mainnet (`8453`) | Oasis Sapphire (`23294`) | Diode L1 (`15`) | Moonbeam (`1284`, Retired) | Live Verified State (`2026-12-26`) |
| --- | --- | --- | --- | --- | --- |
| **Foundation** | `0x3F3CD5038e4ebDf9dDA2332b89520Ae408424006` (Safe 1-of-5) | `0xDA92764BB12E91010D132BcDd8e4a0270EE25fc9` | `0x1000000000000000000000000000000000000000` | `0x3d565Ec28595c1a0710ABCBd8C0F979d31E38704` | Base Safe active (nonce `24`) |
| **DIODE Token** | `0x2bDC3e3441Dd5540eA50920C158405Ccd5727De2` (v1) | — | Native DIODE | `0x434116a99619f2B465A137199C38c1Aab0353913` | Base active |
| **Bridge** | `0x988C891e92678e06bf0e7F01c9327208EE294a5c` (v3) | — | `0x2c303A315a1Ee4c377E28121BaF30146e229731b` | `0xA32a9eD71fBF22e6D197c13725Ad61958e9a4499` | Base v3 deployed (`vault()=0x0`); **L1↔Base bridge will NOT be enabled — UI deactivated in `website#29` (`aca9d5c`) & `diodenetwork-dev-2025#2` (`786e267`)** |
| **DiodeRegistry(Light)** | `0xfbfAF5BfF947869490C05d949c1BA5e260D6bd6E` (**v115**, impl `0x2Bb7fF61...`) | — | `0x5000000000000000000000000000000000000000` | `0xD78653669fd3df4dF8F3141Ffa53462121d117a4` (v114) | Base: **`Version=115`, `FleetArrayLength=2`, `balance=5,577.1299 DIODE`** |
| **DiodeNodeRegistry** | `0xBC7a66a80E760dD0D84f6e39Df6cfD937C6c94F6` (**v105**, impl `0x6E1c9C5e...`) | — | — | `0xc4b466f63c0A31302Bc8A688A7c90e1199Bb6f84` (v104) | Base: **`version=105`, `getNodes=243`, `balance=9,067.97972 DIODE`** |
| **FleetContractFactory** | `0x458b0bd5e346F9C64D07cb275f134E25B310Aa3D` (v110, impl v400 `0x86f28283...`) | — | `0x3a887bee...` | `0xa21D0a54dFee3Ff4B9f82959C09B538863744839` | Base deployed |
| **DevFleet** | `0x5c6ED819886b77017baAf81ef0E7abEAcb17bD1D` (v110) | — | `0x6000000000000000000000000000000000000000` | `0x8aFe08d333f785C818199a5bdc7A52ac6Ffc492A` | Base deployed; **staked `1,077.1299 DIODE`** |
| **Collab Fleet** | `0x136f171cECfe637Db1B6492df6c79b9f09611577` (Proxy8 / v400) | — | — | `0x0d3b95b38846Fa77997e3A56ff06aBDcd4D5d902` | **Deployed & staked (`4,500 DIODE`, `405` devices, Console operator)**; live in Console `1.0.140`; `ddrive#4348` merged (needs OTA) |
| **UpgradeLedger (Plus)** | `0x8c02bBFC24f5f7f4095D8e234263F9d35CbB7a1d` (**v102**) | — | — | `0xc933776dA2F9FdC1E4531aD592A3fe5d0d964737` (v101) | Base: **`Version=102`, `balance=0 DIODE`** |
| **YieldVault** | **NOT DEPLOYED** | — | — | `0x475C7B4dec01F9F524D96Ad1baB8c06558118A97` | Moonbeam-only (**retired from `diode.io/network/` in `website#28`**) |
| **BNS** | `0x87C1D1304944a9EA16aF18CB777E3CeE0D3dACEa` (**v400**) | v1 `0xBC7a66a8...`<br/>v2 `0x6cbf1035...` (v320) | `0xaf60faa5cd840b724742f1af116168276112d6a6` | `0x8a093e3A83F63A00FFFC4729aa55482845a49294` | Base `Version=400` |
| **Drive / Member / Factory** | Factory v4 `0x1a36092d...`, Drive v161 `0x23233d9E...`, Member v124 `0x99553C9b...` | v2 Factory v4 `0x1E568739...`, Drive v160/159, Member v122 | Factory v2 `0x932ca256...`, Drive v159, Member v112 | Factory v2 `0xAf7De307...`, Drive v159 | Base active |
| **ZTNA Contracts** | — | Registry `0xf90314E3...` (**v120**)<br/>Perimeter `0xc33eD24f6686DBb4f7c81F0986f624D1A614D0fa` (**v807**) | — | — | Live Oasis Perimeter is **v807** (default fleet = Base DevFleet `0x5c6ED819…bD1D`, Sourcify `exact_match`) |

---

## 5. Per-Property Status Review

1. **Console (`console.diode.io`):** **Live on Base (`1.0.140`, `90dbcbe`)** after merging PR #68 (`5fb0eca`), updating `KnownFleets`, migrating `fleets.registry_stake_wei` to `:decimal` (fixing SQLite int64 overflow on stakes > `9.22 DIODE`), cutting over Collab Fleet to Base `0x136f171c…1577`, and advancing Base `DiodeRegistryLight` `currentEpoch` `688 → 693` (`0xc629e4f2…0744`). Public `/global-dashboard` verified HTTP `200` on **Epoch `692`** showing `0x136f…1577` (`4500 DIODE`) and `0x5c6e…bd1d` (`1077.1299 DIODE`). *(Note: private repo GitHub Actions hit a billing limit.)*
2. **Node Rewards & Dashboard:** `diode.io/network/` (`website#28` + `#29` → `aca9d5c`, live) and `diodenetwork-dev-2025` (`#1` + `#2` → `786e267`, live on GH Pages) are migrated to Base (`8453`) (`dio_traffic(nodeid, 8453)`, `https://mainnet.base.org`, Base `Registry` v115 / `NodeRegistry` v105 / DevFleet / Collab Fleet) with bridge pages removed. Clean upstream PR **`diocomweb/diodenetwork#9`** is open (preserving `baseurl: "/"`). Live `https://diodenetwork.io/` is served via Diode Gateway → BNS `diodenetwork` (`0x4cd9e222ccadb3ab8f47e785eb7ffb305bda3cc7`, external Werkzeug/Python host not accessible via SSH) and still runs partial Moonbeam code + `/vue/bridge.vue`. `bandwidth_growth_program` remains Moonbeam-only. On-chain Base staking is live (`DiodeRegistryLight` v115 has **2 fleets / `5,577.1299` DIODE** and `DiodeNodeRegistry` v105 has **`243` nodes / `9,067.97972` DIODE**).
3. **Main Website (`diode.io`):** Marketing site and Collab downloads (`1.22.18`, Apple Silicon default) are actively maintained on GitHub Pages. **`aca9d5c` (PRs `#27`, `#28`, `#29`) built and deployed 2026-12-28** — verified live: `/ztna/js/wallet.js` (Oasis BNS v2 `0x6cbf1035…` + `baseSubmitAbi`), `/network/` (Base RPC/contracts, `bridge.vue`/`bridge_list.vue`/`vault.vue` HTTP `404`), and `/vesting/` (`main.f57988a4.chunk.js` with `/b1/:address`). `/multisig/` remains legacy.
4. **Collab Website (`collab.diode.io`):** Actively maintained (weekly SEO posts + Stripe Pricing Tables). No Web3 or `UpgradeLedger` checkout/boost UX exists; `/checkout.html` 404s (live permalink is `/checkout/`). Download links are at `1.22.18` (behind `v1.23.0`).
5. **Update Server (`ddriveupdate.diode.link`):** Live and healthy on Base (`master` @ `ccb59dc`, PR #15 + PR #17 deployed 2026-12-26). Base (`8453`) RPC and Drive factory (`0x1a36092d…c486`) added in `diode.lib.php` and `zones.lib.php` (`get_zone_id` / `zone_filter` verified on `172.104.30.199`), and `cgi.exs` upgraded to `diode_client_ex` `d1827d4` so `ddriveupdate.diode` signs Base (`8453`) / Base DevFleet (`0x5c6e…bd1d`) tickets instead of Moonbeam (`1284`/`689`).
6. **Registry API & Bots:**
   - `registrar-prod.diode.link:8008` (`referral_bot` / `referral_bot_api`) is **DOWN** on the live monitor (`status = 3`, HTTP `404`), and `node_scraper.py` hardcodes Moonbeam (`chain_id = 1284`).
   - `monitor-bot` is live and accurately checking Base/L1/Oasis blocks + Base ETH & Oasis ROSE node balances across 29 monitors (`run` and `watches.exs` are gitignored local/server configs; local workstation `watches.exs` is just an older Moonbeam copy).
7. **Diode Drive / Collab (`ddrive`):** `ddrive` (`v1.23.0`) is actively shipping and Base-ready (embedded Moonbeam→Base zone migration map, Base `UpgradeLedger` Profile Boost). **`ddrive#4348` is merged** (updates hardcoded Collab Fleet `0x0d3b95…` → Base `0x136f171c…1577`) — needs an OTA update to reach clients. Signup still defaults to Diode L1 (`15`).
7c. **Diode Drive Gateway (`diode_drive_gateway` / `share.diode.link`):** **Live on Base (`master` @ `7bb067c`, PR `#29` merged & deployed 2026-12-28)** across `share-dev` (`gateway-dev`), `share` (`gateway`, `154.53.54.101` + `66.94.117.144` dual-IP), and `share2` (`gateway2`, `154.12.242.89`). Pins `diode_client_ex` **`aca533e`** (PR `#40`: `conn_ref`-gated unlinked monitored pollers, allowlist fallback, downgraded transient `subscribe` disconnect logs), adds fast synchronous `FileCache` boot indexing, `{hash, size}` keying, `:file.write_file_info` touches, bounded TTL (`90d`) + LRU (`20 GiB`) eviction with `300s` grace window, and `TempFileManager` boot/periodic orphan sweeps. Verified live on all 3 targets: boot index dropped from `~6m 23s` to **`133ms` (`share-dev`), `227ms` (`share`), and `115ms` (`share2`)**; expired cache eviction + `priv/tmp` cleanup + `logrotate` reduced root disk from **`72G → 16G` (2%)** on `share` and **`55G → 11G` (1%)** on `share2`; live RPC assertions pass on all 3; `share-dev` HTTPS `302`; and **6/6** pinned-IP MD5 downloads returned HTTP `200` immediately post-restart (`share`: `0.34–0.78s`, `5.0–6.7%` CPU / `109 MB` RSS; `share2`: `0.49–0.50s`). *(Note: private repo GitHub Actions hit billing limit and Cursor Bugbot hit usage limit.)*
8. **Plus Staking / Upgrade Contract (`UpgradeLedger` v102):** Deployed on Base (`0x8c02bBFC...`) and wired in `ddrive` (`Model.ProfileBoost`, 10 DIODE/month), currently unused (`0 DIODE`). **Product distinction:** `UpgradeLedger` is a **one-way payment ledger** (`Withdraw` is `onlyOwner`), *not* a user-withdrawable staking/lock contract. `YieldVault` (lock + 15% yield) exists only on Moonbeam.
9. **ZTNA (`diode.io/ztna/` & `ztna.diode.io`):** Both products are kept independent (`diode.io/ztna/` is permissionless with fewer features).
   - **On-chain (`ZTNAPerimeterContract` v807):** Deployed & verified on Oasis Sapphire (`0xc33eD24f6686DBb4f7c81F0986f624D1A614D0fa`, deploy tx `0x9f49b247…6808`, registered on `0xf90314E3…1ACe` via `0xf0722977…7776`). `DEFAULT_FLEET_VALUE` now points to Base DevFleet `0x5c6ED819886b77017baAf81ef0E7abEAcb17bD1D`.
   - **Backend (`ztna_backend` PR `#15` → `1f33a35`):** Merged & rolling-deployed to both **`ztna-dev-api.diode.io`** (`9/9` `api_keys`) and **`ztna-api.diode.io`** (`3/3` `api_keys`) with `7/7` Ecto migrations applied, `diode_client` bumped to `aca533e` (eliminating Moonbeam `block not found` crash loops), safe `version` fallback, camelCase `userAddress` on `is_admin` `:siwe_member`, `perimeter_address`/`fleet_address` normalization, and `delete_key` slot-4 fix. Verified live on both hosts: `version` `v1.1.4-2-g1f33a35` HTTP `200`, `hello` HTTP `200`, unauthenticated `is_admin` HTTP `403`, and **`0` crash-loop/500 errors**.
   - **Frontends:** `diodechain/website#27` (`aca9d5c`: BNS v2, `submitAbi` clone, `addFleetUser` BNS resolution & modal-session race guards) is **live on `diode.io/ztna/`**. `diodechain/ztna-dev#149` (`1209975`: `prod.api_base_url` → `https://ztna-api.diode.io`, BNS v2, dynamic `getTagProperty(DEFAULT_TAG_ID, "fleet")` override lookup, `userAddress`/`user_address` + sequential wallet loading) is merged and **built on private GH Pages (`ztna-dev.diode.io`)**. **Blocked action:** `https://ztna.diode.io/` CNAMEs to `sites.cloudcannon.com` backed by `diodestatic/ztna` (`main`), which returns HTTP `404` / `Repository not found` with current credentials; live `ztna.diode.io/ztna/` still serves `ztna-dev-api.diode.io`, old BNS `0xBC7a66a8…`, and hardcoded `0x6000…`. An admin with `diodestatic/ztna` push access must sync `diodechain/ztna-dev` `main` (`1209975`).
10. **Other Website Features:**
    - **Bridge** (`diode.io/network/`, `diodenetwork-dev-2025`): **Permanently deactivated** — L1↔Base bridge will not be enabled. Removed `bridge.vue`, `bridge_list.vue`, routes, CSS, and `bridgeInMethods`/`bridgeOutMethods` ABIs in `website#29` (`aca9d5c`, live `404`) and `diodenetwork-dev-2025#2` (`786e267`, live `404`; upstream PR `diocomweb/diodenetwork#9`).
    - **Staking / YieldVault:** Retired from `diode.io/network/` in `website#28` (`vault.vue` HTTP `404`, `yieldvault-abi.js`, `vesting-abi.js` removed); contract exists only on Moonbeam.
    - **Vesting** (`diode.io/vesting/`): Rebuilt from `token-vesting-ui#1` (`501e05a`) and live as `main.f57988a4.chunk.js` with `/b1/:addr` (Base DIODE), `/m1/:addr` (Moonbeam), and `/:addr` (L1), plus `ensureChain` & `revoke` fixes.
    - **Explorer** (`diode.io/prenet/`): Has `#/base` & `#/bdns`; minor bug (`base.vue` warns red `< 100 ETH` copied from GLMR; `oasis.vue` uses old explorer URL).
    - **Status** (`diode.io/status/`): Working against `monitor.testnet.diode.io`.
    - **Multisig** (`diode.io/multisig/`): Legacy Gnosis MultiSig UI; superseded by Safe.global on Base.
11. **`diode_client`, `diode_client_ex` & `diode_node`:**
    - `diode_node` is **live on all 6 seed nodes as `v2.4.18-27-gbdd15e2`** (PRs `#44`–`#52` merged & validated one-by-one 2026-12-27 with `--exclude=releases/COOKIE`): `#45` (`ChainList` nil fix), `#46` (`TicketStore`/`BinaryLRU` memory + `LocalLock`), `#47` (Base RPC resilience/rotation/caching), `#48` (log noise reduction), `#49` (frozen-chain `dio_traffic`/`resolve_block`/WS pong), `#50` (canonical JSON-RPC `QUANTITY` encoding), `#51` (supervised `:chains_epoch_block_cache`, drop `blockreq.com`, retry recent-only/archive restrictions), and `#52` (in-flight read-only RPC failover on WS `:DOWN`). Validated live on all 6/6 seeds: **30/30** `dio_traffic([8453])` HTTP `200` (`eu1`/`eu2` `~235–450ms` warm), **6/6** `dio_traffic([1284])` HTTP `200`, **0** leading-zero short hex params, **8/1,929** (`0.4%`) Base RPC error rate, `:cached_693=65328122` under live supervised owner PID, `blockreq.com` absent, and `us1` RSS dropped `1.24 GB → 500 MB`. Also add `eu2` to `deployment/update_all.sh`.
    - `diode_client` **`v1.18.12`** (`fa39c30`, 2026-12-26) is **published as Latest** on GitHub Releases (8/8 assets, built in ~17 min via PR `#323` macOS Intel cross-compile on `macos-15`) and **live on `diode.link`** with persisted Base DevFleet `0x5c6e…bd1d` (PR `#324` validates frozen Moonbeam `1284`/`689` tickets against Moonbeam's final head and logs effective `TicketFleetAddr()`; verified **0** outdated-ticket warnings across live traffic).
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

- **Already credited on Base:** **`10,380,676.37 / 10,404,696.50` DIODE (99.77%)** across Phases `1`, `2.1`, `2.2`, `2.4`, `2.5`, `2.6`, **`2.7`**, and **`2.8`** (Foundation Safe nonce `24`).
- **Remaining:** **`24,020.14` DIODE** across Phases `2.9`–`2.10` (+ skipped Phase `2.3` `10.95` DIODE).

| Phase | Bucket | Holders | DIODE | Status |
| --- | --- | ---: | ---: | --- |
| 1 | EOA wallets | 744 | 156,964.12 | **Done** (2026-10-03) |
| 2.1 | Foundation multisig | 1 | 5,224,340.62 | **Done** (2026-10-07) |
| 2.2 | Diode-held contracts (`YieldVault` reserve, IBTC multisig, token proxy) | 3 | 151,410.88 | **Done** (2026-10-17) |
| 2.3 | Gnosis Safes (third-party) | 2 | 10.95 | Skipped (2026-10-08) |
| 2.4 | `DriveMember` identities | 27 | 9,368.56 | **Done** (2026-10-08) |
| 2.5 | OZ `TokenVesting` | 36 | 99,864.29 | **Done** (2026-10-18) |
| 2.6 | `YieldVault` vestings | 55 | 4,715,570.35 | **Done** (2026-10-18) |
| **2.7** | **Fleet stakes (`DiodeRegistryLight`)** | 1 holder, 44 fleets | **14,089.56** | **Done** (2026-12-26) |
| **2.8** | **Node stakes (`DiodeNodeRegistry`)** | 1 holder, 243 nodes | **9,067.98** | **Done** (2026-12-26) |
| 2.9 | DEX LP pairs (WGLMR / xcUSDT / xcUSDC) | 3 pools | 23,406.96 | Not started |
| 2.10 | Other unclassified contracts | 7 | 602.22 | Not started |

### Critical Prerequisite Before Running Any Migration Script
Both external Base Foundation Safe upgrades are recorded in `../moonbeam_end_of_life/migration/safe-external.log`:
- Nonce `18 → 19` (2026-12-20): `DiodeRegistryLight` **v115** upgrade — `tx=0x417348e7bc8743aca28d252429fa77bf10f56cda6f612f0ad4ca106434621590`
- Nonce `19 → 20` (2026-12-26): `DiodeNodeRegistry` **v105** upgrade — `tx=0x0c97a8bbd6fe4cfeb509beaa6fdb064d2f6cfad1bd370f9209fe1ac57903cdb3`

### Phase 2.7 — Fleet Stakes (`14,089.56` DIODE) — **DONE (2026-12-26)**
- Safe tx nonce `23 → 24` (`45` mints): `0x2fb340983c6f4d0ae8311b7145e01b68bdb6899ae7af5ce2fd3ef1ce6d1090a4`.
- **Base Collab Fleet deployed:** `0x136f171cECfe637Db1B6492df6c79b9f09611577` (Proxy8 / v400, create tx `0x8c94c15440717cc265c2cd5ee7feade2189a5a969ac456b9f05c0a7b4b389f1c`), populated with all **405** Moonbeam devices (`AddDeviceBatch` × 5), staked **`4,500` DIODE** (`0xd70230c1a7dc59c13de75e1120862d9a7b786a887ddfe3ba741b625c1e41b33e`), and transferred operator/accountant to Console wallet `0x16685ec02A1160DcA36fCB54B9673b4BA547b26C` (`0x3a9c3adb7f6a73b6ed4e44aea5fd4ba82dba328cb65c746373f733eab0d98550`).
- **Base DevFleet staked:** `0x5c6ED819886b77017baAf81ef0E7abEAcb17bD1D` staked **`1,077.1299` DIODE** (`0x8fb99740988d21aa4cec695e0e1a27f95e63b6a5844bcb1aae2068f49f6ca651`).
- **42 dormant fleets (`8,489.56` DIODE):** 0 in Console DB, 0 active in epoch `688`, all 33 unique accountants are EOAs (`Operator == Accountant`; `0xe8caea0a…33ad` is EIP-7702 delegated EOA) — credited directly to the 33 EOA accountants on Base.
- **Remainder (`22.8701` DIODE = `0.228701` foundation + `22.641399` unclaimed relay rewards):** credited to Base Foundation Safe.
- **Next:** Ship a `ddrive` OTA update with merged `ddrive#4348` (`0x136f171cECfe637Db1B6492df6c79b9f09611577`). *(Console cutover complete on `1.0.140`.)*

### Phase 2.8 — Node Stakes (`9,067.97972` DIODE) — **DONE (2026-12-26)**
- Upgraded Base `DiodeNodeRegistry` (`0xBC7a66a80E760dD0D84f6e39Df6cfD937C6c94F6`) to **v105** (impl `0x6E1c9C5eeC605Db8498e97a4F1f3130aE16af24a`, tx `0x0c97a8bbd6fe4cfeb509beaa6fdb064d2f6cfad1bd370f9209fe1ac57903cdb3`).
- Migrated all **243** Moonbeam nodes in 3 Safe MultiSend batches of 81 (nonces `20`–`22`: `0x0387fc26…a588`, `0x9c145659…4252`, `0xdc5c63cb…879a`).
- Verified live: `getNodes().length = 243`, `getNodesAbove(1 DIODE).length = 243`, `Token.balanceOf(proxy) = 9,067.97972 DIODE`.

### Phase 2.9, Phase 2.10 & Snapshot Block
- **Phase 2.9 (`23,406.96` DIODE across 3 DEX LP pools):** Needs LP holder + reserve export at snapshot block before deciding pro-rata LP credit vs. Foundation.
- **Phase 2.10 (`602.22` DIODE across 7 contracts):** Includes `0xc933776d…` (`65.14 DIODE`), which matches **Moonbeam `UpgradeLedger` v101** in `deployments/moonbeam.md`. Remaining 6 contracts (Disrupt NFT `20`, two contracts owned by `0x2bF67Dd7…` totaling `500`, opaque `17.08`, and two dust balances `< 0.01`) need recipient/dust decisions.
- **Open snapshot decision:** `info.txt` lists block `16676897`, whereas all exports and Phases `1`–`2.6` used block **`16572459`** (6 holders differ between the two blocks).

---

## 8. Actionable TODO List

The working prioritized checklist is maintained in the local (non-committed) `TODO.md` at the root of this repository.
