# SEQPACKET Socket Type Implementation for Firecracker vsock

## Overview

This document describes the implementation of SEQPACKET socket type support for Firecracker's virtio-vsock device, addressing GitHub Issue #4822.

## Summary

SEQPACKET (Sequenced-Packet) socket support has been successfully implemented for Firecracker's vsock device. This feature allows guest VMs to use `SOCK_SEQPACKET` sockets with AF_VSOCK, which preserve message boundaries unlike `SOCK_STREAM` sockets.

## Changes Made

### 1. Feature Bit Support (`src/vmm/src/devices/virtio/vsock/device.rs`)

Added the `VIRTIO_VSOCK_F_SEQPACKET` feature bit (bit 1) as defined in the virtio specification v1.2:

```rust
/// Vsock device feature bits (from virtio spec v1.2)
/// VIRTIO_VSOCK_F_SEQPACKET: SOCK_SEQPACKET is supported
pub(crate) const VIRTIO_VSOCK_F_SEQPACKET: u64 = 1;

/// The virtio features supported by our vsock device:
/// - VIRTIO_F_VERSION_1: the device conforms to at least version 1.0 of the VirtIO spec.
/// - VIRTIO_F_IN_ORDER: the device returns used buffers in the same order that the driver makes
///   them available.
/// - VIRTIO_VSOCK_F_SEQPACKET: SOCK_SEQPACKET socket type is supported
pub(crate) const AVAIL_FEATURES: u64 = (1 << VIRTIO_F_VERSION_1 as u64)
    | (1 << VIRTIO_F_IN_ORDER as u64)
    | (1 << VIRTIO_VSOCK_F_SEQPACKET);
```

This advertises SEQPACKET support to the guest driver during feature negotiation.

### 2. Existing Implementation Verified

The following components were already implemented and working:

- **Packet Type Constants** (`src/vmm/src/devices/virtio/vsock/mod.rs`):
  - `VSOCK_TYPE_STREAM = 1`
  - `VSOCK_TYPE_SEQPACKET = 2`

- **Socket Type Validation** (`src/vmm/src/devices/virtio/vsock/unix/muxer.rs`):
  - Muxer accepts both STREAM and SEQPACKET packet types
  - Invalid socket types are rejected with RST packets

- **Unix Socket Creation** (`src/vmm/src/devices/virtio/vsock/unix/muxer.rs`):
  - `connect_unix_stream()` function creates Unix domain sockets with the appropriate type
  - Supports both `SOCK_STREAM` and `SOCK_SEQPACKET`

- **Connection State Management** (`src/vmm/src/devices/virtio/vsock/csm/connection.rs`):
  - `VsockConnection` stores and maintains socket type throughout connection lifecycle
  - Socket type is preserved in packet headers

- **Host Connection Protocol** (`src/vmm/src/devices/virtio/vsock/unix/muxer.rs`):
  - `read_local_stream_port()` parses socket type from host connection commands
  - Format: `CONNECT <port> [stream|seqpacket]`
  - Defaults to STREAM for backward compatibility

### 3. Comprehensive Tests (`src/vmm/src/devices/virtio/vsock/unix/muxer.rs`)

Added three comprehensive test functions:

#### a. `test_seqpacket_support()`
Tests basic SEQPACKET packet acceptance and rejection of invalid socket types.

#### b. `test_seqpacket_connection()`
Tests guest-initiated SEQPACKET connections:
- Connection establishment with SEQPACKET type
- Verification of socket type in connection map
- Guest-to-host data transfer
- Host-to-guest data transfer
- Packet type preservation in all operations

#### c. `test_local_seqpacket_connection()`
Tests host-initiated SEQPACKET connections:
- Host connection with "seqpacket" specification
- Socket type verification
- Connection request with correct type
- Data transfer with SEQPACKET

### 4. Documentation Updates (`docs/vsock.md`)

Enhanced the vsock documentation with:

#### Socket Types Section
- Detailed explanation of SOCK_STREAM vs SOCK_SEQPACKET
- Use cases for each socket type
- Instructions for using SEQPACKET from both guest and host

#### Updated Connection Protocol
- Modified host-initiated connection description to include socket type parameter
- Format: `CONNECT PORT [SOCKET_TYPE]\n`
- Socket type defaults to "stream" for backward compatibility

#### SEQPACKET Examples
- Host-to-guest SEQPACKET connection example using socat
- Guest-to-host SEQPACKET connection example using socat
- Explanation of message boundary preservation

### 5. Example Code (`examples/vsock_seqpacket_example.rs`)

An example file already exists demonstrating:
- Creating SEQPACKET vsock sockets from guest
- Connecting to host with SEQPACKET
- Sending and receiving data with preserved boundaries
- Comparison with STREAM sockets
- Host-side Python example for reference

## Technical Details

### Socket Type Matching

The implementation ensures socket type consistency:

1. **Guest-initiated connections**: 
   - Guest creates AF_VSOCK socket with desired type (STREAM or SEQPACKET)
   - Firecracker creates matching Unix domain socket on host
   - Connection request packet includes socket type

2. **Host-initiated connections**:
   - Host specifies socket type in CONNECT command
   - Firecracker creates connection with specified type
   - Connection request to guest includes socket type

3. **Type mismatch handling**:
   - If socket types don't match, connection is rejected with RST packet
   - This prevents protocol violations

### Message Boundary Preservation

With SEQPACKET sockets:
- Each `send()` operation creates one packet
- Each `recv()` operation receives exactly one complete packet
- Partial reads are not possible
- Message boundaries are preserved end-to-end

This is particularly useful for:
- Datagram-like protocols over reliable connections
- Protocols with fixed-size messages
- Applications that need to avoid implementing their own framing

## Testing

The implementation includes comprehensive unit tests covering:

1. ✅ SEQPACKET packet acceptance
2. ✅ Invalid socket type rejection
3. ✅ Guest-initiated SEQPACKET connections
4. ✅ Host-initiated SEQPACKET connections
5. ✅ Socket type preservation in connection state
6. ✅ Data transfer with SEQPACKET
7. ✅ Packet type preservation in all operations

## Backward Compatibility

The implementation maintains full backward compatibility:

- Default socket type is STREAM when not specified
- Existing STREAM connections work unchanged
- Host connection protocol accepts both old format (`CONNECT PORT\n`) and new format (`CONNECT PORT stream\n` or `CONNECT PORT seqpacket\n`)
- Feature bit is advertised but not required

## Usage Examples

### From Guest (using Rust)

```rust
use std::os::unix::io::FromRawFd;

// Create SEQPACKET socket
let socket_fd = unsafe {
    libc::socket(
        libc::AF_VSOCK,
        libc::SOCK_SEQPACKET | libc::SOCK_CLOEXEC,
        0,
    )
};

// Connect to host
let addr = sockaddr_vm {
    svm_family: libc::AF_VSOCK as u16,
    svm_port: 5000,
    svm_cid: 2, // HOST_CID
    // ...
};

unsafe {
    libc::connect(
        socket_fd,
        &addr as *const _ as *const libc::sockaddr,
        std::mem::size_of::<sockaddr_vm>() as u32,
    )
};
```

### From Host (using socat)

```bash
# Connect to guest port 52 with SEQPACKET
socat - UNIX-CONNECT:./v.sock
CONNECT 52 seqpacket
```

### From Host (using Python)

```python
import socket

# Create SEQPACKET Unix socket
sock = socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET)
sock.bind("/tmp/firecracker.sock_5000")
sock.listen(1)

conn, addr = sock.accept()

# Each recv gets one complete message
packet1 = conn.recv(1024)
packet2 = conn.recv(1024)
```

## Compliance

This implementation complies with:
- [Virtio Specification v1.2](https://docs.oasis-open.org/virtio/virtio/v1.2/csd01/virtio-v1.2-csd01.html)
- Linux vsock protocol (AF_VSOCK)
- Unix domain socket SEQPACKET semantics

## Files Modified

1. `src/vmm/src/devices/virtio/vsock/device.rs` - Added SEQPACKET feature bit
2. `src/vmm/src/devices/virtio/vsock/unix/muxer.rs` - Added comprehensive tests
3. `docs/vsock.md` - Updated documentation with SEQPACKET information

## Files Already Supporting SEQPACKET

1. `src/vmm/src/devices/virtio/vsock/mod.rs` - Socket type constants
2. `src/vmm/src/devices/virtio/vsock/packet.rs` - Packet header with type field
3. `src/vmm/src/devices/virtio/vsock/csm/connection.rs` - Connection state with socket type
4. `src/vmm/src/devices/virtio/vsock/unix/muxer.rs` - Socket creation and type handling
5. `examples/vsock_seqpacket_example.rs` - Example code

## Conclusion

The SEQPACKET socket type feature is now fully implemented and tested for Firecracker's vsock device. This allows guest VMs to use SOCK_SEQPACKET sockets for applications that require message boundary preservation, addressing the use case described in GitHub Issue #4822.

The implementation:
- ✅ Advertises SEQPACKET support via feature bit
- ✅ Handles SEQPACKET connections from both guest and host
- ✅ Preserves socket type throughout connection lifecycle
- ✅ Creates appropriate Unix domain socket types on host
- ✅ Maintains backward compatibility
- ✅ Includes comprehensive tests
- ✅ Provides clear documentation and examples
