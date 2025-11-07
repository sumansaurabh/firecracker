#!/bin/bash
# Test script for SEQPACKET vsock support
# This script demonstrates how to test the SEQPACKET implementation

echo "=== Firecracker SEQPACKET Vsock Test Script ==="
echo ""
echo "This script provides examples of how to test the SEQPACKET implementation."
echo "Note: Actual testing requires a running Firecracker VM with the updated code."
echo ""

echo "1. Building Firecracker with SEQPACKET support:"
echo "   cargo build --release"
echo ""

echo "2. On the HOST side, create a SEQPACKET Unix socket listener:"
echo "   Example Python code:"
cat << 'EOF'
   
   import socket
   import os
   
   # Remove existing socket if present
   socket_path = "/tmp/firecracker.sock_500"
   if os.path.exists(socket_path):
       os.unlink(socket_path)
   
   # Create SEQPACKET socket
   sock = socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET)
   sock.bind(socket_path)
   sock.listen(1)
   
   print(f"Listening on {socket_path} with SOCK_SEQPACKET")
   
   conn, addr = sock.accept()
   print("Connection accepted!")
   
   # Receive messages (boundaries preserved)
   while True:
       data = conn.recv(1024)
       if not data:
           break
       print(f"Received message: {data} (length: {len(data)})")
       conn.send(b"ACK")
   
   conn.close()
   sock.close()
EOF
echo ""

echo "3. On the GUEST side (inside VM), connect with SEQPACKET:"
echo "   Example C code:"
cat << 'EOF'
   
   #include <stdio.h>
   #include <stdlib.h>
   #include <string.h>
   #include <unistd.h>
   #include <sys/socket.h>
   #include <linux/vm_sockets.h>
   
   int main() {
       int sockfd;
       struct sockaddr_vm addr;
       
       // Create SEQPACKET vsock socket
       sockfd = socket(AF_VSOCK, SOCK_SEQPACKET, 0);
       if (sockfd < 0) {
           perror("socket");
           return 1;
       }
       
       // Connect to host (CID 2) on port 500
       memset(&addr, 0, sizeof(addr));
       addr.svm_family = AF_VSOCK;
       addr.svm_cid = 2;  // Host CID
       addr.svm_port = 500;
       
       if (connect(sockfd, (struct sockaddr*)&addr, sizeof(addr)) < 0) {
           perror("connect");
           close(sockfd);
           return 1;
       }
       
       printf("Connected to host via SEQPACKET vsock!\n");
       
       // Send messages (boundaries will be preserved)
       const char *msg1 = "Message 1";
       const char *msg2 = "Message 2";
       const char *msg3 = "Message 3";
       
       send(sockfd, msg1, strlen(msg1), 0);
       send(sockfd, msg2, strlen(msg2), 0);
       send(sockfd, msg3, strlen(msg3), 0);
       
       printf("Sent 3 separate messages\n");
       
       // Receive responses
       char buf[1024];
       for (int i = 0; i < 3; i++) {
           ssize_t n = recv(sockfd, buf, sizeof(buf), 0);
           if (n > 0) {
               buf[n] = '\0';
               printf("Received: %s\n", buf);
           }
       }
       
       close(sockfd);
       return 0;
   }
EOF
echo ""

echo "4. Compile the guest code:"
echo "   gcc -o test_seqpacket test_seqpacket.c"
echo ""

echo "5. Run Firecracker with the updated binary:"
echo "   ./firecracker --api-sock /tmp/firecracker.socket"
echo ""

echo "6. Configure vsock device via API:"
cat << 'EOF'
   curl -X PUT 'http://localhost/vsock' \
     -H 'Content-Type: application/json' \
     -d '{
       "guest_cid": 3,
       "uds_path": "/tmp/firecracker.sock"
     }'
EOF
echo ""

echo "7. Verify feature negotiation:"
echo "   - Check that VIRTIO_VSOCK_F_SEQPACKET (bit 1) is advertised"
echo "   - Guest driver should acknowledge the feature"
echo ""

echo "8. Test scenarios:"
echo "   a) STREAM socket (backward compatibility):"
echo "      - Guest: socket(AF_VSOCK, SOCK_STREAM, 0)"
echo "      - Host: socket(AF_UNIX, SOCK_STREAM, 0)"
echo "      - Should work as before"
echo ""
echo "   b) SEQPACKET socket (new feature):"
echo "      - Guest: socket(AF_VSOCK, SOCK_SEQPACKET, 0)"
echo "      - Host: socket(AF_UNIX, SOCK_SEQPACKET, 0)"
echo "      - Message boundaries should be preserved"
echo ""
echo "   c) Socket type mismatch:"
echo "      - Guest: SOCK_SEQPACKET, Host: SOCK_STREAM"
echo "      - Connection should fail (ECONNREFUSED)"
echo ""

echo "=== Expected Results ==="
echo "- STREAM connections continue to work (backward compatibility)"
echo "- SEQPACKET connections preserve message boundaries"
echo "- Socket type mismatches are properly rejected"
echo "- Feature is only available when negotiated"
echo ""

echo "=== Debugging Tips ==="
echo "- Check Firecracker logs for vsock connection events"
echo "- Use strace to verify socket types: strace -e socket,connect"
echo "- Verify feature bits: cat /sys/bus/virtio/devices/virtio*/features"
echo ""
