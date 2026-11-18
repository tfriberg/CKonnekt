//
//  OsxConnectDNS.h
//  A small wrapper around Bonjour service registration.
//
//  The app owns its TCP listener through SwiftNIO, so the port it listens on
//  is already taken by the time the service is advertised. Network framework
//  cannot advertise a port it did not bind, so the registration goes through
//  the dns_sd API directly.
//

#ifndef OSXCONNECT_DNS_H
#define OSXCONNECT_DNS_H

#include <stdint.h>

/// A handle to a registered Bonjour service.
typedef struct OsxConnectDNSRegistration *OsxConnectDNSRegistration;

/// Called when the registration succeeds, and when it fails.
///
/// The error is zero when the service was registered.
typedef void (*OsxConnectDNSCallback)(void *context, int32_t error);

/// Registers a Bonjour service.
///
/// The name must be unique on the network. The app uses its device id, which
/// is unique by construction.
///
/// - Parameters:
///   - name: The instance name, which the phone reads as the device id.
///   - type: The service type, such as `_kdeconnect._udp`.
///   - domain: The domain, which is `local.` for a local network.
///   - port: The port the app listens on.
///   - txt: The TXT record bytes.
///   - txtLength: The number of TXT record bytes.
///   - context: Passed back to the callback.
///   - callback: Called when the registration finishes.
/// - Returns: A handle, or null when the service could not be registered.
OsxConnectDNSRegistration OsxConnectDNSRegister(
    const char *name,
    const char *type,
    const char *domain,
    uint16_t port,
    const uint8_t *txt,
    uint16_t txtLength,
    void *context,
    OsxConnectDNSCallback callback
);

/// Removes a registration.
///
/// The service is torn down in the background, so this returns right away.
void OsxConnectDNSUnregister(OsxConnectDNSRegistration registration);

#endif /* OSXCONNECT_DNS_H */
