// Example demonstrating SEQPACKET socket type usage with Firecracker vsock
// This example shows how to use SOCK_SEQPACKET from a guest VM

use std::io::{Read, Write};
use std::os::unix::io::FromRawFd;

const VSOCK_HOST_CID: u32 = 2;
const VSOCK_PORT: u32 = 5000;

/// Example: Connect to host using SEQPACKET socket
fn connect_seqpacket() -> Result<(), Box<dyn std::error::Error>> {
    // Create a SEQPACKET vsock socket
    let socket_fd = unsafe {
        libc::socket(
            libc::AF_VSOCK,
            libc::SOCK_SEQPACKET | libc::SOCK_CLOEXEC,
            0,
        )
    };

    if socket_fd < 0 {
        return Err("Failed to create socket".into());
    }

    // Prepare sockaddr_vm structure
    #[repr(C)]
    struct sockaddr_vm {
        svm_family: u16,
        svm_reserved1: u16,
        svm_port: u32,
        svm_cid: u32,
        svm_flags: u32,
        svm_zero: [u8; 4],
    }

    let addr = sockaddr_vm {
        svm_family: libc::AF_VSOCK as u16,
        svm_reserved1: 0,
        svm_port: VSOCK_PORT,
        svm_cid: VSOCK_HOST_CID,
        svm_flags: 0,
        svm_zero: [0; 4],
    };

    // Connect to the host
    let ret = unsafe {
        libc::connect(
            socket_fd,
            &addr as *const sockaddr_vm as *const libc::sockaddr,
            std::mem::size_of::<sockaddr_vm>() as u32,
        )
    };

    if ret < 0 {
        unsafe { libc::close(socket_fd) };
        return Err("Failed to connect".into());
    }

    println!("Connected to host via SEQPACKET socket");

    // Convert to a Rust file handle for easier I/O
    let mut stream = unsafe { std::fs::File::from_raw_fd(socket_fd) };

    // Send a message (packet boundaries are preserved)
    let message1 = b"First packet";
    stream.write_all(message1)?;
    println!("Sent: {:?}", std::str::from_utf8(message1)?);

    let message2 = b"Second packet";
    stream.write_all(message2)?;
    println!("Sent: {:?}", std::str::from_utf8(message2)?);

    // Receive response (each read gets one complete packet)
    let mut buffer = [0u8; 1024];
    let n = stream.read(&mut buffer)?;
    println!("Received packet 1: {:?}", std::str::from_utf8(&buffer[..n])?);

    let n = stream.read(&mut buffer)?;
    println!("Received packet 2: {:?}", std::str::from_utf8(&buffer[..n])?);

    Ok(())
}

/// Example: Connect to host using traditional STREAM socket (for comparison)
fn connect_stream() -> Result<(), Box<dyn std::error::Error>> {
    // Create a STREAM vsock socket
    let socket_fd = unsafe {
        libc::socket(
            libc::AF_VSOCK,
            libc::SOCK_STREAM | libc::SOCK_CLOEXEC,
            0,
        )
    };

    if socket_fd < 0 {
        return Err("Failed to create socket".into());
    }

    // ... (rest of connection code similar to SEQPACKET example)
    // The key difference: STREAM may combine multiple writes into one read,
    // while SEQPACKET preserves message boundaries

    println!("Connected to host via STREAM socket");
    Ok(())
}

fn main() {
    println!("Firecracker vsock SEQPACKET Example");
    println!("====================================\n");

    match connect_seqpacket() {
        Ok(()) => println!("\nSEQPACKET connection successful!"),
        Err(e) => eprintln!("Error: {}", e),
    }
}

// Host-side example (Python)
// 
// import socket
// import os
// 
// # Create a SEQPACKET Unix domain socket
// sock_path = "/tmp/firecracker.sock_5000"
// if os.path.exists(sock_path):
//     os.unlink(sock_path)
// 
// server = socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET)
// server.bind(sock_path)
// server.listen(1)
// 
// print(f"Listening on {sock_path}")
// conn, addr = server.accept()
// 
// # Receive packets (boundaries preserved)
// packet1 = conn.recv(1024)
// print(f"Received packet 1: {packet1}")
// 
// packet2 = conn.recv(1024)
// print(f"Received packet 2: {packet2}")
// 
// # Send responses
// conn.send(b"Response to packet 1")
// conn.send(b"Response to packet 2")
// 
// conn.close()
// server.close()
