# SEQPACKET Socket Type Implementation for Firecracker Vsock

## Overview
This implementation adds support for SOCK_SEQPACKET socket type to Firecracker's vsock device, as requested in GitHub Issue #4822. The SEQPACKET socket type preserves message boundaries, which is useful for VMs relaying datagrams over vsock.

## Changes Made

### 1. Added Constants and Feature Flags

**File: `src/vmm/src/devices/virtio/vsock/mod.rs`**
- Added `VSOCK_TYPE_SEQPACKET = 2` constant to the uapi module
- This constant represents the SEQPACKET socket type as defined in the virtio vsock specification v1.2

**File: `src/vmm/src/devices/virtio/vsock/device.rs`**
- Added `VIRTIO_VSOCK_F_SEQPACKET` feature flag (bit 1)
- Updated `AVAIL_FEATURES` to include the SEQPACKET feature flag
- The device now advertises SEQPACKET support to the guest driver

### 2. Updated Packet Validation

**File: `src/vmm/src/devices/virtio/vsock/unix/muxer.rs`**
- Modified `send_pkt()` to accept both `VSOCK_TYPE_STREAM` and `VSOCK_TYPE_SEQPACKET` packet types
- Previously, only STREAM packets were accepted; now SEQPACKET packets are also valid

### 3. Added Socket Type Tracking

**File: `src/vmm/src/devices/virtio/vsock/csm/connection.rs`**
- Added `socket_type: u16` field to `VsockConnection` struct
- Updated `new_peer_init()` constructor to accept and store socket type
- Updated `new_local_init()` constructor to accept and store socket type
- Modified `init_pkt_hdr()` to use the stored socket type instead of hardcoded `VSOCK_TYPE_STREAM`
- Updated all test code to pass `uapi::VSOCK_TYPE_STREAM` to constructors

### 4. Unix Socket Creation with Correct Type

**File: `src/vmm/src/devices/virtio/vsock/unix/muxer.rs`**
- Added `create_unix_stream()` helper function that creates Unix domain sockets with the appropriate type:
  - Uses `libc::SOCK_STREAM` for `VSOCK_TYPE_STREAM` packets
  - Uses `libc::SOCK_SEQPACKET` for `VSOCK_TYPE_SEQPACKET` packets
- The function uses raw socket APIs (`libc::socket`, `libc::connect`) to create sockets with the correct type
- Sets non-blocking mode and CLOEXEC flags appropriately
- Updated `handle_peer_request_pkt()` to use `create_unix_stream()` instead of `UnixStream::connect()`
- Updated `new_local_init()` call to pass socket type (defaults to STREAM for host-initiated connections)

## Technical Details

### Socket Type Matching
The implementation ensures that the Unix domain socket type on the host matches the vsock socket type requested by the guest:
- Guest opens `SOCK_STREAM` vsock → Host creates `SOCK_STREAM` Unix socket
- Guest opens `SOCK_SEQPACKET` vsock → Host creates `SOCK_SEQPACKET` Unix socket

### Backward Compatibility
The implementation maintains full backward compatibility:
- Existing SOCK_STREAM connections continue to work as before
- The feature is only available when negotiated between guest and host
- Host-initiated connections default to SOCK_STREAM

### Connection Lifecycle
1. Guest sends connection request packet with socket type in header
2. Muxer validates packet type (STREAM or SEQPACKET)
3. Muxer creates Unix socket with matching type
4. Connection object stores socket type
5. All subsequent packets use the stored socket type

## Testing Recommendations

To test this implementation:

1. **Build the project:**
   ```bash
   cargo build --release
   ```

2. **Test SOCK_STREAM (existing functionality):**
   - Verify existing vsock connections still work
   - Ensure backward compatibility

3. **Test SOCK_SEQPACKET (new functionality):**
   - From guest VM, create SOCK_SEQPACKET vsock socket:
     ```c
     int fd = socket(AF_VSOCK, SOCK_SEQPACKET, 0);
     struct sockaddr_vm addr = {
         .svm_family = AF_VSOCK,
         .svm_cid = 2,  // Host CID
         .svm_port = 500
     };
     connect(fd, (struct sockaddr*)&addr, sizeof(addr));
     ```
   - On host, create matching SOCK_SEQPACKET Unix socket listening on port 500
   - Verify message boundaries are preserved

4. **Test socket type mismatch:**
   - Guest opens SOCK_SEQPACKET, host has SOCK_STREAM listener
   - Should fail to connect (connection refused)

5. **Test feature negotiation:**
   - Verify VIRTIO_VSOCK_F_SEQPACKET is advertised in device features
   - Verify guest driver can negotiate the feature

## Files Modified

1. `src/vmm/src/devices/virtio/vsock/mod.rs` - Added VSOCK_TYPE_SEQPACKET constant
2. `src/vmm/src/devices/virtio/vsock/device.rs` - Added feature flag and updated AVAIL_FEATURES
3. `src/vmm/src/devices/virtio/vsock/csm/connection.rs` - Added socket_type field and tracking
4. `src/vmm/src/devices/virtio/vsock/unix/muxer.rs` - Added create_unix_stream() and updated connection creation

## Compliance

This implementation follows the VirtIO vsock specification v1.2:
- https://docs.oasis-open.org/virtio/virtio/v1.2/csd01/virtio-v1.2-csd01.html
- Implements VIRTIO_VSOCK_F_SEQPACKET feature as specified
- Maintains compatibility with existing STREAM socket type
