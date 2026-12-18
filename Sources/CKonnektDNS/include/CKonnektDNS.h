//
//  CKonnektDNS.h
//  A small wrapper around the Bonjour API.
//
//  The app owns its TCP listener through SwiftNIO, so the port it listens on
//  is already taken by the time the service is advertised. Network framework
//  cannot advertise a port it did not bind, so the registration goes through
//  the dns_sd API directly.
//
//  The browse goes through the same API, for two reasons. The advertisement
//  and the browse then speak one language instead of two. And the local
//  network privacy check in Network framework stops a browse before it sends
//  a query, while mDNSResponder keeps working, which is what the phone on
//  the other side of the router needs.
//
//  The address of a service comes from a record query rather than from
//  DNSServiceResolve, because the resolve does not answer on a dispatch
//  queue on macOS 26, while the record query does.
//

#ifndef CKONNEKT_DNS_H
#define CKONNEKT_DNS_H

#include <stdint.h>

/// A handle to a registered Bonjour service.
typedef struct CKonnektDNSRegistration *CKonnektDNSRegistration;

/// A handle to a Bonjour browse.
typedef struct CKonnektDNSBrowse *CKonnektDNSBrowse;

/// Called when the registration succeeds, and when it fails.
///
/// The error is zero when the service was registered.
typedef void (*CKonnektDNSCallback)(void *context, int32_t error);

/// What a browse found.
typedef enum {
    /// A service appeared on the network.
    CKonnektDNSBrowseFound = 0,
    /// A service went away.
    CKonnektDNSBrowseRemoved = 1,
} CKonnektDNSBrowseEvent;

/// Called for every service the browse finds, and when one goes away.
///
/// The name is the instance name, which for KDE Connect is the device id.
/// The host is the name the service can be reached at, and the port is the
/// port it listens on, in the order the computer stores numbers in. The TXT
/// record is the raw bytes of the record, which may be null.
typedef void (*CKonnektDNSBrowseCallback)(
    void *context,
    int32_t event,
    const char *name,
    const char *host,
    uint16_t port,
    const uint8_t *txt,
    uint16_t txtLength
);

/// Called when the browse fails.
///
/// The error is a dns_sd error code.
typedef void (*CKonnektDNSBrowseErrorCallback)(void *context, int32_t error);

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
CKonnektDNSRegistration CKonnektDNSRegister(
    const char *name,
    const char *type,
    const char *domain,
    uint16_t port,
    const uint8_t *txt,
    uint16_t txtLength,
    void *context,
    CKonnektDNSCallback callback
);

/// Removes a registration.
///
/// The service is torn down in the background, so this returns right away.
void CKonnektDNSUnregister(CKonnektDNSRegistration registration);

/// Changes the TXT record of a registered service.
///
/// The record carries the name this Mac shows on the phone, so the record
/// is changed when the user renames the Mac. The change is made in the
/// background, because the Bonjour reference belongs to the queue it was
/// scheduled on.
///
/// - Parameters:
///   - registration: The handle the service was registered with.
///   - txt: The new TXT record bytes.
///   - txtLength: The number of TXT record bytes.
/// - Returns: Zero when the record was changed, or a dns_sd error code.
int32_t CKonnektDNSUpdateRecord(
    CKonnektDNSRegistration registration,
    const uint8_t *txt,
    uint16_t txtLength
);

/// Looks for services of a type on the local network.
///
/// Every service that appears is looked up before it is reported, so the
/// callback gets the host, the port and the TXT record in one go.
///
/// - Parameters:
///   - type: The service type, such as `_kdeconnect._udp`.
///   - domain: The domain, which is `local.` for a local network.
///   - context: Passed back to the callbacks.
///   - callback: Called for every service that appears or goes away.
///   - errorCallback: Called when the browse fails.
/// - Returns: A handle, or null when the browse could not be started.
CKonnektDNSBrowse CKonnektDNSBrowseServices(
    const char *type,
    const char *domain,
    void *context,
    CKonnektDNSBrowseCallback callback,
    CKonnektDNSBrowseErrorCallback errorCallback
);

/// Stops a browse.
///
/// The browse is torn down in the background, so this returns right away.
void CKonnektDNSBrowseStop(CKonnektDNSBrowse browse);

#endif /* CKONNEKT_DNS_H */
