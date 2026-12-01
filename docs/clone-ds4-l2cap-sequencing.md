# Clone DualShock 4: HID interrupt-channel connection rejected during setup

Tested on 2 December 2026. A controller sold as a copy of a DualShock 4 would
flash in pairing mode but never become usable on the Switch. Its existing
MissionControl VID/PID mapping was correct. A controller-specific patch to the
Switch Bluetooth module fixed connection by waiting for **both directions of
HID control-channel configuration to complete before opening the HID interrupt
channel**.

This is a documented workaround for one tested unit and one Bluetooth-module
build, not a general fix for every clone controller.

## Device and software

| Item | Observed value |
| --- | --- |
| Advertised Bluetooth name | `DUALSHOCK 4 Wireless Controller` |
| Bluetooth vendor/product IDs | `0x054c:0x09cc` |
| Controller firmware reported by macOS | `1.0.0` |
| Label on the controller | `CUH-ZCT2E`; the user identified it as a copy |
| Address prefix | `8C:41:F2`; the patch checks the complete address of the tested unit |
| Transport | Bluetooth Classic HID/ACL |
| Installed MissionControl | Official v0.16.1, release `47e5d82e` |
| Source checkout used for investigation | `71a837f` |
| Verified Bluetooth module build ID | `064521C83399E09105D9A190688BF8B8C2C7F17C` |

The exact displayed Horizon OS and Atmosphère version strings were not recorded.
The verified module build ID, rather than an assumed firmware version, was used
to select and validate all code offsets. The IDs above are also used by genuine
Sony controllers, so they are insufficient to identify this clone safely.

## Initial installation check

The installed MissionControl NSP matched the official release, but
`atmosphere/contents/010000000000bd00/flags/boot2.flag` was missing. Restoring that
empty startup flag and rebooting allowed the genuine PS5 controller to work and
confirmed `mc.mitm` was running. The copy PS4 controller still failed to connect.

That installation repair and the clone compatibility patch were separate fixes.
The failing and successful L2CAP traces described below were captured after
MissionControl was enabled.

## What the failing trace showed

The controller was discovered and a Bluetooth link was established. Separate
HCI tracing showed successful simple pairing and authentication. The detailed
setup trace also showed successful SDP exchanges and encryption being enabled.
The failure occurred later, when establishing the HID channels:

1. The Switch requested HID **control**, PSM `0x0011`.
2. The controller accepted it: local CID `0x004e`, remote CID `0x0041`.
3. The Switch requested HID **interrupt**, PSM `0x0013`, local CID `0x004d`,
   **before control-channel configuration had finished**.
4. The controller rejected the interrupt connection with L2CAP result
   `0x0004`, **Connection refused — no resources available**.
5. The Switch began closing the accepted control channel. The outstanding
   control Configuration Response arrived only after the interrupt rejection.
6. The ACL link ended with HCI reason `0x13`, Remote User Terminated Connection.

Selected ACL packets, with the four-byte HCI ACL header included:

| Direction | Meaning | Packet |
| --- | --- | --- |
| Switch → controller | Control Connection Request | `0b000c00080001000204040011004e00` |
| Controller → Switch | Control Connection Response: success | `0b2010000c0001000304080041004e0000000000` |
| Switch → controller | Interrupt Connection Request, sent early | `0b000c00080001000205040013004d00` |
| Controller → Switch | Interrupt Connection Response: result `0x0004` | `0b2010000c0001000305080000004d0004000000` |
| Controller → Switch | Control Configuration Response: success, arriving later | `0b200e000a000100050606004e0000000000` |

The protocol result is not evidence that the controller physically ran out of
RAM. The observed sequence and successful workaround point to a channel-setup
ordering incompatibility. The controller's internal firmware was not inspected.

## The fix

The Nintendo Bluetooth binary opens the interrupt channel from its outgoing
HID security-completion path. For the tested controller only, the patch defers
that operation until the control channel has completed configuration in both
directions. Both configuration callbacks are checked so either ordering of the
peer's Configuration Request and Configuration Response works.

Conceptually:

```text
on successful outgoing HID security completion:
    if this is the target controller and control configuration is incomplete:
        defer the interrupt-channel request
    else:
        continue the original connection path

after recording either successful control configuration event:
    if this is the target controller,
       this side initiated the connection,
       the connection is in the deferred state,
       both control configuration directions are complete,
       and no interrupt channel has been allocated:
        continue the original interrupt-channel connection path
    else:
        preserve the original callback behavior
```

Authentication and encryption remain in place. No additional VID/PID mapping,
device-class bypass, or change to DualShock 4 input parsing was needed. The
installed `exefs.nsp` remains the official v0.16.1 binary; this is an additional
Atmosphère loader patch to the Bluetooth system module.

The approach is consistent with the older Broadcom-derived Android HID host
implementation, which also waits for both control-configuration flags before
initiating the interrupt connection. See
[Android's `hidh_conn.c`](https://android.googlesource.com/platform/system/bt/+/444a8da807abaf5f9e813ce70c56a79160495fb3/stack/hid/hidh_conn.c),
particularly `hidh_l2cif_config_ind` and `hidh_l2cif_config_cfm`. This is a
reference for the sequencing approach, not a claim that the Nintendo binary is
identical to that source.

### Implementation and artifacts

All offsets below are relative to the loaded Bluetooth text base, not absolute
addresses. Function names were inferred by comparison with the HID host logic.

| Hook offset | Purpose |
| --- | --- |
| `0x0d6a70` | Defer the outgoing interrupt-open path for the target until control configuration completes |
| `0x0d7784` | Record the configuration-indication flags and check whether the deferred connection can continue |
| `0x0d7894` | Record the configuration-confirmation flags and perform the same check |

The helper preserves the condition flags needed by the original callbacks and
uses their verified, matching stack layouts to enter the existing interrupt-open
block. Existing success and failure paths restore the saved registers. Added
instructions occupy verified zero-filled alignment gaps after terminal branches
or returns. The 15 records do not overlap the 28 official MissionControl patch
records for this module build.

- [Installed IPS32 patch](../exefs_patches/clone_ds4_sequence/064521C83399E09105D9A190688BF8B8C2C7F17C.ips)
- [AArch64 assembly listing](clone-ds4-sequence/hid_sequence.S)
- [Exact before/after bytes and record offsets](clone-ds4-sequence/manifest.json)
- [Validation summary](clone-ds4-sequence/validation.json)

The IPS is **307 bytes**, containing 15 records and 208 replacement/code bytes.
IPS record offsets include the `0x100` NSO-header adjustment. The assembly listing
uses module-relative `.org` positions; its entire assembled text is not itself
an installable patch. The manifest identifies the ranges placed into the IPS.

Patch SHA-256:

```text
f6fcfc44ad53ea065c6413e9d1ed366d5e34abc73b1a19dac11f32addac5e112
```

## Validation and observed result

**Local emulation:** 93 AArch64 scenarios passed using Unicorn. These covered
both control-configuration orders, multiple device slots, stack and callee-saved
register preservation, security/configuration/allocation failures, and unchanged
behavior for nonmatching addresses. External L2CAP/security APIs were stubbed;
these tests alone do not establish hardware compatibility.

**Live hardware:** After installing the IPS and rebooting, all 15 records were
read back from the running Bluetooth module and matched the prepared patch.
The next trace showed:

1. The control channel was accepted and fully configured.
2. Only then did the Switch request the interrupt channel.
3. The controller accepted the interrupt channel with result `0x0000`.
4. Interrupt-channel configuration completed and three HID input reports were
   captured (`0xa1`, report ID `0x01`). The trace then detached successfully.
5. The user confirmed pairing and HOME-menu operation.

Hardware breakpoints briefly paused processing during capture, so the trace
timestamps are not latency measurements. The original failure also occurred
without tracing. This investigation did not establish compatibility across
multiple clone models or a repeated long-duration regression run with genuine
controllers.

## Separate issue: HOME works, but games ignore input

After Bluetooth pairing was fixed, the controller could navigate HOME and was
shown in the first controller slot, but Cuphead and Mario + Rabbids Kingdom
Battle did not handle its input as expected. Changing controller order alone did
not resolve that symptom.

The user subsequently confirmed that the suggested console-side input setup
resolved the remaining problem. The exact console model and which of the two
model-specific steps below was used were not recorded, so that detail should not
be inferred:

- **Switch Lite:** Connect the wireless controller, then select **System Settings
  → Controllers and Sensors → Console Button Input → Off**, and relaunch the game.
- **Switch / OLED:** Test with the Joy-Cons detached, or in docked mode.

These are documented steps for games that ignore a Pro Controller in handheld
mode. MissionControl presents the controller as a Pro Controller. See
[Nintendo's Console Button Input instructions](https://www.nintendo.com/au/support/articles/how-to-enable-disable-the-console-button-input/)
and [Koei Tecmo's controller troubleshooting](https://support.koeitecmo.info/hc/en-us/articles/47831158380569--Switch-Nintendo-Switch-Pro-controller-does-not-work-for-playing-the-game).
On Switch Lite, Console Button Input automatically returns to On after sleep or
restart. This setting is separate from MissionControl and the Bluetooth IPS.

## Installation, rollback, and scope

The tested patch is stored at:

```text
SD:/atmosphere/exefs_patches/clone_ds4_sequence/064521C83399E09105D9A190688BF8B8C2C7F17C.ips
```

It accompanies the normal MissionControl installation and takes effect after an
Atmosphère reboot. To undo this workaround, remove only that IPS and reboot.
Keep the official `bluetooth_patches` directory and MissionControl startup flag.

The included patch matches one complete Bluetooth address and one verified
module build. It will not fix arbitrary controllers with the same VID/PID or
address prefix. Do not rename it to another build ID: the code offsets and
instruction layout must be revalidated for any other Bluetooth binary. A broader
upstream implementation would need a reliable quirk-selection mechanism and
additional device/firmware testing.

Temporary debugger settings were removed after capture, and the compatibility
patch does not enable a debugger or require FTP during normal use. No Bluetooth
link keys, authentication-command parameters, full system-module dumps, or local
network addresses are included in this report.
