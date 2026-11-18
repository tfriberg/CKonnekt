//
//  dns.c
//  The Bonjour registration behind OsxConnectDNS.h.
//

#include "include/OsxConnectDNS.h"

#include <arpa/inet.h>
#include <dns_sd.h>
#include <stdlib.h>
#include <string.h>

struct OsxConnectDNSRegistration {
    DNSServiceRef service;
    void *context;
    OsxConnectDNSCallback callback;
};

/// The queue every registration is scheduled on.
///
/// It is serial, so a registration and its teardown never overlap. It is
/// created once and kept for the life of the process, which also means the
/// queue is never released while a reference still points at it.
static dispatch_queue_t OsxConnectDNSQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("com.ckonnekt.osxconnect.bonjour", DISPATCH_QUEUE_SERIAL);
    });
    return queue;
}

/// Reports the outcome of a registration back to the caller.
static void OsxConnectDNSRegistrationReply(
    DNSServiceRef service,
    DNSServiceFlags flags,
    DNSServiceErrorType errorCode,
    const char *name,
    const char *regtype,
    const char *domain,
    void *context
) {
    (void)service;
    (void)flags;
    (void)name;
    (void)regtype;
    (void)domain;

    struct OsxConnectDNSRegistration *registration =
        (struct OsxConnectDNSRegistration *)context;
    if (registration == NULL || registration->callback == NULL) {
        return;
    }
    registration->callback(registration->context, (int32_t)errorCode);
}

OsxConnectDNSRegistration OsxConnectDNSRegister(
    const char *name,
    const char *type,
    const char *domain,
    uint16_t port,
    const uint8_t *txt,
    uint16_t txtLength,
    void *context,
    OsxConnectDNSCallback callback
) {
    if (name == NULL || type == NULL || domain == NULL) {
        return NULL;
    }

    struct OsxConnectDNSRegistration *registration =
        calloc(1, sizeof(struct OsxConnectDNSRegistration));
    if (registration == NULL) {
        return NULL;
    }

    registration->context = context;
    registration->callback = callback;

    DNSServiceErrorType error = DNSServiceRegister(
        &registration->service,
        0,
        0,
        name,
        type,
        domain,
        NULL,
        htons(port),
        txtLength,
        txt,
        OsxConnectDNSRegistrationReply,
        registration
    );

    if (error != kDNSServiceErr_NoError) {
        free(registration);
        return NULL;
    }

    // Scheduling the reference on the queue is what delivers the callback.
    error = DNSServiceSetDispatchQueue(registration->service, OsxConnectDNSQueue());
    if (error != kDNSServiceErr_NoError) {
        DNSServiceRefDeallocate(registration->service);
        free(registration);
        return NULL;
    }

    return registration;
}

void OsxConnectDNSUnregister(OsxConnectDNSRegistration registration) {
    if (registration == NULL) {
        return;
    }

    // The reference has to be torn down on the queue it was scheduled on, so
    // the work moves there and the caller's thread is not held up.
    dispatch_async(OsxConnectDNSQueue(), ^{
        DNSServiceRefDeallocate(registration->service);
        free(registration);
    });
}
