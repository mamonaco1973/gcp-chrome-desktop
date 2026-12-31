# Chrome Remote Desktop on Google Cloud: Windows Server 2025 + Xubuntu

Two cloud desktops you reach from any browser with **Chrome Remote Desktop**
(CRD): a **Windows Server 2025** host and an **Xubuntu** (Xfce) desktop on
**Ubuntu 26.04 LTS**. Neither host is open to the internet. Each one connects
out to Google, and your browser meets it there with a PIN.

The goal is as few manual steps as possible. `./apply.sh` builds everything.
The only manual part is pasting one Google code per host, because CRD
deliberately won't let a script do that. No Active Directory is involved;
each host has one local account.

| Piece | Where | Role |
|---|---|---|
| **Xubuntu desktop** | `crd-xubuntu` VM | Packer-built image (Xfce, XRDP, CRD host, Chrome) |
| **Windows Server 2025** | `crd-windows` VM | CRD host (curtain mode) and Chrome installed at first boot |
| **Secret Manager** | project | crduser's password (the same on both hosts) and the CRD PIN |
| **IAP tunnel** | Google | carries each one-time code to its host over SSH |
| **Chrome Remote Desktop** | Google | sign-in, device list, session relay |

## Architecture

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="architecture-dark.svg">
  <img alt="Packer builds a Chrome Desktop image (Xfce, XRDP and the Chrome Remote Desktop host) from Canonical's Ubuntu 26.04 LTS image, and the Xubuntu desktop is launched from it. A Windows Server 2025 host runs beside it. Both hosts read their crduser password and the Chrome Remote Desktop PIN from Secret Manager, and both make outbound HTTPS connections to Google's Chrome Remote Desktop service, where your browser gets a one-time code and later connects with the PIN. register-crd.sh on your workstation sends each code to its host over SSH in an IAP tunnel, which runs start-host on Xubuntu and remoting_start_host on Windows. The firewall accepts connections from Google's IAP range only, so neither host is open to the internet." src="architecture-light.svg">
</picture>

Regenerate with `python3 make_diagram.py`.

- **`01-network/`**: the VPC (`crd-vpc`) with one subnet and one firewall rule,
  and the two secrets: `crduser_credentials_crd` and `pin_crd`.
- **`02-packer/`**: builds a deliberately light Xubuntu image from Canonical's
  Ubuntu 26.04 image: `xubuntu-desktop-minimal`, XRDP with an Xfce session,
  the CRD host (`crd.sh`) and Google Chrome. It's a CRD demo, not a
  development machine.
- **`03-servers/`**: the two hosts and their service account, which can read
  the two secrets and nothing else.
- **`register-crd.sh`**: links each host to your Google account.

## Why one manual step remains

A CRD host joins your account with a one-time code from
[remotedesktop.google.com/headless](https://remotedesktop.google.com/headless).
The code:

- **works for one host**, so two hosts need two codes,
- **expires within minutes**, so it can't be supplied before the build,
- **needs an interactive Google sign-in**, so a script can't fetch it without
  storing your Google credentials.

Everything around it is scripted. You get the code in **your own** browser,
and `register-crd.sh` runs the host's registration command through an IAP
tunnel. You never log into either host to set it up.

## Prerequisites

* [A Google Cloud Account](https://console.cloud.google.com/)
* [Install gcloud CLI](https://cloud.google.com/sdk/docs/install)
* [Install Terraform](https://developer.hashicorp.com/terraform/install)
* [Install Packer](https://developer.hashicorp.com/packer/install)
* [Install jq](https://jqlang.github.io/jq/download/)
* A Google account for Chrome Remote Desktop

Put a service account key in the repository root as `credentials.json`.
Terraform and Packer use it, and `check_env.sh` activates it and runs
`api_setup.sh`, which enables the APIs the build needs. If this is your first
time watching our content, we recommend starting with this video:
[GCP + Terraform: Easy Setup](https://youtu.be/3spJpYX4f7I).

## Deploy

```bash
git clone https://github.com/mamonaco1973/gcp-chrome-desktop.git
cd gcp-chrome-desktop
./apply.sh         # 1: VPC + secrets  2: image (Packer)  3: hosts  then validate.sh
./register-crd.sh  # link both hosts to your Google account
```

`apply.sh` ends with `validate.sh`, which waits for both hosts to finish their
first boot, checks them, and prints the PIN and the sign-in. Registration is a
separate step: run `./register-crd.sh` from an interactive terminal. For each
host it prompts:

```
In your browser, open: https://remotedesktop.google.com/headless
Sign in, click Begin > Next > Authorize, and copy the command shown
(any OS tab) or just the code. It expires in a few minutes.
Paste for Xubuntu desktop (Enter to skip):
```

Paste the whole command or just the `4/0A...` code; the script extracts the
code. If it has expired, the script asks for a fresh one. Use
`./register-crd.sh linux` or `./register-crd.sh windows` for one host.

## Build time and cost

`./apply.sh` takes about 16 minutes, about 8 of them building the Xubuntu
image.

While it is up the lab costs about **$0.25 an hour** in `us-central1`:

| Item | Per hour |
|---|---|
| Two `e2-standard-2` VMs | $0.134 |
| Windows Server license (2 vCPUs) | $0.092 |
| Disks (32 GB + 50 GB, balanced) | $0.011 |
| Two public IP addresses | $0.010 |

Run `./destroy.sh` when you finish.

## Connect

1. Open [remotedesktop.google.com/access](https://remotedesktop.google.com/access),
   signed in to the same Google account. **GCP - Xubuntu 26.04** and
   **GCP - Windows 2025** are listed as online.
2. **Xubuntu:** enter the PIN. CRD starts an Xfce session as crduser; there is
   no second login.
3. **Windows:** enter the PIN, then pick **Chrome Remote Desktop user** at the
   bottom left of the sign-in screen and type crduser's password. Windows
   pre-selects a different account: the one `gcloud compute ssh` created, named
   after your local user, when the scripts connected. CRD runs in curtain mode
   (below), so the desktop resizes to your browser window.

Ordinary clients still work through an IAP tunnel:

```bash
# XRDP or RDP: then connect an RDP client to localhost:53389 as crduser
gcloud compute start-iap-tunnel crd-windows 3389 \
  --local-host-port=localhost:53389 --zone us-central1-a

# A shell on either host
gcloud compute ssh crd-xubuntu --zone us-central1-a --tunnel-through-iap
```

## How it works

- **Xubuntu.** The image has the CRD host from Google's `.deb`, and
  `/etc/skel/.chrome-remote-desktop-session` starts Xfce through
  `/etc/X11/Xsession`. At first boot the startup script creates `crduser` with
  the password from Secret Manager. Registration runs `start-host` as crduser,
  which then enables `chrome-remote-desktop@crduser` with `sudo -k`. That is
  why crduser has passwordless sudo.
- **Windows.** The startup script creates `crduser` (Administrators, Remote
  Desktop Users) and installs the CRD host and Chrome. Google Cloud runs a
  startup script on every boot, so the script records how far it got:
  the first boot does the work and restarts, and the second writes the ready
  marker. Registration runs `remoting_start_host.exe` over Google's SSH server
  for Windows, which the `enable-windows-ssh` metadata turns on.
- **Windows curtain mode.** CRD normally mirrors the console, which on a cloud
  VM is a basic display with few sizes. `RemoteAccessHostRequireCurtain` makes
  it connect through a local RDP session instead: any resolution, and the
  console stays blank. Google's setup for it needs RDP without Network Level
  Authentication, so NLA is off. The script also turns off the Ctrl+Alt+Del
  prompt, which is what needs the restart.
- **One login for both hosts:** `crduser` with a `<word>-<6 digits>` password.
  The PIN is 6 digits, because CRD PINs are digits only.

## Firewall

```
internet ──✗──▶ either host
Google IAP ─22, 3389─▶ both hosts        (after a Google sign-in)
both hosts ─443 out─▶ Google (CRD, Secret Manager)
```

`crd-allow-iap` is the only rule, and it admits only Google's IAP range,
`35.235.240.0/20`. CRD itself needs no inbound rule at all. The hosts have
public addresses for outbound traffic, and `validate.sh` tries ports 22 and
3389 on them from your computer to prove they are closed. Packer's temporary
build VM is reached the same way.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `validate.sh` waits a long time on Windows | Expected: Windows boots, installs two programs and restarts. Its log is `C:\ProgramData\crd\startup.log`. |
| Registration fails with an OAuth or invalid-grant error | The code expired or was already used. Paste a fresh one; the script asks again. |
| The host shows **offline** after registering | Xubuntu: `systemctl status chrome-remote-desktop@crduser`. Windows: `Get-Service chromoting`. |
| Xubuntu CRD session is a black screen or closes | crduser may also be logged in over XRDP; one Xfce session per user at a time. Sign out of XRDP. |
| Xubuntu's first boot failed | `sudo cat /root/startup.log` |
| `apply.sh` reuses an image after you edit `02-packer/` | It builds one only if none exists. Delete the old one: `gcloud compute images delete NAME`. |

## Teardown

```bash
./destroy.sh       # hosts, image, VPC and secrets, then checks nothing is left
```

The hosts stay in your CRD device list as offline. Delete **GCP - Xubuntu 26.04**
and **GCP - Windows 2025** at [remotedesktop.google.com/access](https://remotedesktop.google.com/access).
There is no supported way to script this, so it stays manual.

## Notes

- **Lab only.** Windows RDP runs without NLA (curtain mode needs it), and
  crduser is an administrator on both hosts.
- One PIN serves both hosts. Running `./register-crd.sh` again re-registers a
  host with the current `pin_crd`.
