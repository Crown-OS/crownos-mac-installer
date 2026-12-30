#ifndef CROWNOS_DESCRIPTOR_CHANNEL_H
#define CROWNOS_DESCRIPTOR_CHANNEL_H

/// Receives one file descriptor from a UNIX socket, as `authopen -stdoutpipe`
/// sends it. Returns -1 when the message holds no descriptor.
int crownos_receive_descriptor(int socket);

/// The sending side, for tests. Returns 0 on success.
int crownos_send_descriptor(int socket, int descriptor);

#endif
