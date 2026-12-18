//
//  dns.c
//  The Bonjour registration, browse and record lookup behind CKonnektDNS.h.
//

#include "include/CKonnektDNS.h"

#include <arpa/inet.h>
#include <dns_sd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

struct CKonnektDNSRegistration {
    DNSServiceRef service;
    void *context;
    CKonnektDNSCallback callback;
};

/// One service that is being looked up.
///
/// A browse reports every service once per interface it is on, so several
/// lookups can be in flight at the same time. Each one keeps its own name,
/// because the answer does not carry it in a shape that can be trusted on
/// its own.
struct CKonnektDNSLookup {
    /// The browse this lookup belongs to.
    struct CKonnektDNSBrowse *browse;
    /// The instance name of the service.
    char *name;
    /// The host the service can be reached at.
    char *host;
    /// The port the service listens on.
    uint16_t port;
    /// The raw bytes of the text record.
    uint8_t *txt;
    /// The number of bytes in the text record.
    uint16_t txtLength;
    /// True when the address has arrived.
    int haveAddress;
    /// True when the text record has arrived.
    int haveText;
    /// True when the service has been reported once.
    int reported;
    /// True when the service has been reported with an address.
    int reportedAddress;
    /// The query that is being answered.
    DNSServiceRef query;
    /// The next lookup in the list.
    struct CKonnektDNSLookup *next;
};

struct CKonnektDNSBrowse {
    DNSServiceRef browse;
    /// The services that are being looked up right now.
    struct CKonnektDNSLookup *lookups;
    void *context;
    CKonnektDNSBrowseCallback callback;
    CKonnektDNSBrowseErrorCallback errorCallback;
    /// The type and domain, needed to build the full name of a service.
    char *type;
    char *domain;
};

/// The queue every registration, browse and lookup is scheduled on.
///
/// It is serial, so a registration and its teardown never overlap. It is
/// created once and kept for the life of the process, which also means the
/// queue is never released while a reference still points at it.
static dispatch_queue_t CKonnektDNSQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("com.ckonnekt.app.bonjour", DISPATCH_QUEUE_SERIAL);
    });
    return queue;
}

/// Copies a string into memory the browse owns.
static char *CKonnektDNSCopy(const char *text) {
    if (text == NULL) {
        return NULL;
    }
    size_t length = strlen(text) + 1;
    char *copy = malloc(length);
    if (copy == NULL) {
        return NULL;
    }
    memcpy(copy, text, length);
    return copy;
}

/// Reports the outcome of a registration back to the caller.
static void CKonnektDNSRegistrationReply(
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

    struct CKonnektDNSRegistration *registration =
        (struct CKonnektDNSRegistration *)context;
    if (registration == NULL || registration->callback == NULL) {
        return;
    }
    registration->callback(registration->context, (int32_t)errorCode);
}

CKonnektDNSRegistration CKonnektDNSRegister(
    const char *name,
    const char *type,
    const char *domain,
    uint16_t port,
    const uint8_t *txt,
    uint16_t txtLength,
    void *context,
    CKonnektDNSCallback callback
) {
    if (name == NULL || type == NULL || domain == NULL) {
        return NULL;
    }

    struct CKonnektDNSRegistration *registration =
        calloc(1, sizeof(struct CKonnektDNSRegistration));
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
        CKonnektDNSRegistrationReply,
        registration
    );

    if (error != kDNSServiceErr_NoError) {
        free(registration);
        return NULL;
    }

    // Scheduling the reference on the queue is what delivers the callback.
    error = DNSServiceSetDispatchQueue(registration->service, CKonnektDNSQueue());
    if (error != kDNSServiceErr_NoError) {
        DNSServiceRefDeallocate(registration->service);
        free(registration);
        return NULL;
    }

    return registration;
}

void CKonnektDNSUnregister(CKonnektDNSRegistration registration) {
    if (registration == NULL) {
        return;
    }

    // The reference has to be torn down on the queue it was scheduled on, so
    // the work moves there and the caller's thread is not held up.
    dispatch_async(CKonnektDNSQueue(), ^{
        DNSServiceRefDeallocate(registration->service);
        free(registration);
    });
}

int32_t CKonnektDNSUpdateRecord(
    CKonnektDNSRegistration registration,
    const uint8_t *txt,
    uint16_t txtLength
) {
    if (registration == NULL) {
        return (int32_t)kDNSServiceErr_Invalid;
    }

    // The record belongs to the service, and the service belongs to the
    // queue it was scheduled on, so the change is made there.
    __block int32_t result = kDNSServiceErr_NoError;
    dispatch_sync(CKonnektDNSQueue(), ^{
        DNSServiceErrorType error = DNSServiceUpdateRecord(
            registration->service,
            NULL,
            0,
            txtLength,
            txt,
            0
        );
        result = (int32_t)error;
    });
    return result;
}

/// Reports a service to the caller.
static void CKonnektDNSReport(
    struct CKonnektDNSBrowse *browse,
    int32_t event,
    const char *name,
    const char *host,
    uint16_t port,
    const uint8_t *txt,
    uint16_t txtLength
) {
    if (browse == NULL || browse->callback == NULL) {
        return;
    }
    browse->callback(browse->context, event, name, host, port, txt, txtLength);
}

/// Takes a lookup out of the list of the browse it belongs to.
static void CKonnektDNSForgetLookup(
    struct CKonnektDNSBrowse *browse,
    struct CKonnektDNSLookup *lookup
) {
    struct CKonnektDNSLookup *current = browse->lookups;
    struct CKonnektDNSLookup *previous = NULL;
    while (current != NULL) {
        if (current == lookup) {
            if (previous == NULL) {
                browse->lookups = current->next;
            } else {
                previous->next = current->next;
            }
            return;
        }
        previous = current;
        current = current->next;
    }
}

/// Finds the lookup that belongs to a service, if there is one.
static struct CKonnektDNSLookup *CKonnektDNSFindLookup(
    struct CKonnektDNSBrowse *browse,
    const char *name
) {
    if (name == NULL) {
        return NULL;
    }
    struct CKonnektDNSLookup *current = browse->lookups;
    while (current != NULL) {
        if (current->name != NULL && strcmp(current->name, name) == 0) {
            return current;
        }
        current = current->next;
    }
    return NULL;
}

/// Reads the host and the port out of an SRV record.
///
/// The record holds a priority, a weight, a port and the name of the host.
/// The host is written as labels with a length in front of each one.
static int CKonnektDNSParsesrv(
    const uint8_t *data,
    uint16_t length,
    char **host,
    uint16_t *port
) {
    if (data == NULL || length < 7) {
        return 0;
    }

    *port = (uint16_t)(((uint16_t)data[4] << 8) | (uint16_t)data[5]);

    char buffer[256];
    uint16_t out = 0;
    uint16_t index = 6;
    int first = 1;
    while (index < length) {
        uint8_t label = data[index];
        index++;
        if (label == 0) {
            break;
        }
        if (index + label > length) {
            return 0;
        }
        if (!first && out + 1 < sizeof(buffer)) {
            buffer[out++] = '.';
        }
        first = 0;
        if (out + label >= sizeof(buffer)) {
            return 0;
        }
        memcpy(buffer + out, data + index, label);
        out += label;
        index += label;
    }
    buffer[out] = '\0';

    *host = CKonnektDNSCopy(buffer);
    return *host != NULL;
}

/// Reports the answer to a record query.
///
/// The query asks for every record of the service at once, so the address
/// and the text record arrive in the same batch.
///
/// The text record holds the identity of the device, so the service is
/// reported as soon as that arrives, even when the address does not. A
/// phone whose address record has gone stale is still worth reporting:
/// the phone opens a connection to this Mac when it hears the broadcast,
/// and that connection carries the address.
static void CKonnektDNSQueryReply(
    DNSServiceRef sdref,
    DNSServiceFlags flags,
    uint32_t interfaceIndex,
    DNSServiceErrorType errorCode,
    const char *fullname,
    uint16_t rrType,
    uint16_t rrClass,
    uint16_t rdlen,
    const void *rdata,
    uint32_t ttl,
    void *context
) {
    (void)flags;
    (void)interfaceIndex;
    (void)fullname;
    (void)rrClass;
    (void)ttl;

    struct CKonnektDNSLookup *lookup = (struct CKonnektDNSLookup *)context;
    if (lookup == NULL) {
        DNSServiceRefDeallocate(sdref);
        return;
    }

    struct CKonnektDNSBrowse *browse = lookup->browse;

    if (errorCode == kDNSServiceErr_NoError && rdata != NULL) {
        const uint8_t *bytes = (const uint8_t *)rdata;
        if (rrType == kDNSServiceType_SRV && !lookup->haveAddress) {
            if (CKonnektDNSParsesrv(bytes, rdlen, &lookup->host, &lookup->port)) {
                lookup->haveAddress = 1;
            }
        } else if (rrType == kDNSServiceType_TXT && !lookup->haveText) {
            lookup->txt = malloc(rdlen == 0 ? 1 : rdlen);
            if (lookup->txt != NULL) {
                memcpy(lookup->txt, bytes, rdlen);
                lookup->txtLength = rdlen;
                lookup->haveText = 1;
            }
        }
    }

    if (!lookup->haveText) {
        return;
    }

    // The identity is known. Report the service, with the address when it
    // is there. The address can arrive after this, and then the service is
    // reported again with the address.
    int shouldReport = !lookup->reported
        || (lookup->haveAddress && !lookup->reportedAddress);
    if (shouldReport) {
        lookup->reported = 1;
        if (lookup->haveAddress) {
            lookup->reportedAddress = 1;
        }
        CKonnektDNSReport(
            browse,
            CKonnektDNSBrowseFound,
            lookup->name,
            lookup->host,
            lookup->port,
            lookup->txt,
            lookup->txtLength
        );
    }

    if (!lookup->haveAddress) {
        // The query stays open until the address arrives.
        return;
    }

    // Everything is known now. The query has done its work, so it stops.
    CKonnektDNSForgetLookup(browse, lookup);
    free(lookup->host);
    free(lookup->txt);
    free(lookup->name);
    free(lookup);
    DNSServiceRefDeallocate(sdref);
}

/// The browse found a service, or lost one.
static void CKonnektDNSBrowseReply(
    DNSServiceRef sdref,
    DNSServiceFlags flags,
    uint32_t interfaceIndex,
    DNSServiceErrorType errorCode,
    const char *name,
    const char *regtype,
    const char *domain,
    void *context
) {
    (void)sdref;
    (void)regtype;
    // The lookup below asks on any interface, so the one the browse came
    // from is not needed.
    (void)interfaceIndex;

    struct CKonnektDNSBrowse *browse = (struct CKonnektDNSBrowse *)context;
    if (browse == NULL) {
        return;
    }

    if (errorCode != kDNSServiceErr_NoError) {
        if (browse->errorCallback != NULL) {
            browse->errorCallback(browse->context, (int32_t)errorCode);
        }
        return;
    }

    if ((flags & kDNSServiceFlagsAdd) == 0) {
        // The service went away, or it was renamed.
        CKonnektDNSReport(
            browse,
            CKonnektDNSBrowseRemoved,
            name,
            NULL,
            0,
            NULL,
            0
        );
        return;
    }

    // A service is reported once per interface it is on. The lookup only
    // runs once, because the answer is the same on every interface.
    if (CKonnektDNSFindLookup(browse, name) != NULL) {
        return;
    }

    // Look up the records of the service, so the caller gets the host, the
    // port and the text record in one go.
    char fullname[512];
    fullname[0] = '\0';
    snprintf(
        fullname,
        sizeof(fullname),
        "%s.%s.%s",
        name,
        browse->type == NULL ? "" : browse->type,
        browse->domain == NULL ? "" : browse->domain
    );

    struct CKonnektDNSLookup *lookup = calloc(1, sizeof(struct CKonnektDNSLookup));
    if (lookup == NULL) {
        return;
    }
    lookup->browse = browse;
    lookup->name = CKonnektDNSCopy(name);
    lookup->next = browse->lookups;
    browse->lookups = lookup;

    DNSServiceErrorType error = DNSServiceQueryRecord(
        &lookup->query,
        0,
        // The service is announced on every interface the phone is on, and
        // the record with the address is not on all of them. The query asks
        // on any interface, so the address is found wherever it is.
        kDNSServiceInterfaceIndexAny,
        fullname,
        255,
        kDNSServiceClass_IN,
        CKonnektDNSQueryReply,
        lookup
    );
    if (error != kDNSServiceErr_NoError) {
        CKonnektDNSForgetLookup(browse, lookup);
        free(lookup->name);
        free(lookup);
        if (browse->errorCallback != NULL) {
            browse->errorCallback(browse->context, (int32_t)error);
        }
        return;
    }
    DNSServiceSetDispatchQueue(lookup->query, CKonnektDNSQueue());
}

CKonnektDNSBrowse CKonnektDNSBrowseServices(
    const char *type,
    const char *domain,
    void *context,
    CKonnektDNSBrowseCallback callback,
    CKonnektDNSBrowseErrorCallback errorCallback
) {
    if (type == NULL || domain == NULL) {
        return NULL;
    }

    struct CKonnektDNSBrowse *browse = calloc(1, sizeof(struct CKonnektDNSBrowse));
    if (browse == NULL) {
        return NULL;
    }

    browse->context = context;
    browse->callback = callback;
    browse->errorCallback = errorCallback;
    browse->type = CKonnektDNSCopy(type);
    browse->domain = CKonnektDNSCopy(domain);

    DNSServiceErrorType error = DNSServiceBrowse(
        &browse->browse,
        0,
        0,
        type,
        domain,
        CKonnektDNSBrowseReply,
        browse
    );
    if (error != kDNSServiceErr_NoError) {
        free(browse->type);
        free(browse->domain);
        free(browse);
        return NULL;
    }

    error = DNSServiceSetDispatchQueue(browse->browse, CKonnektDNSQueue());
    if (error != kDNSServiceErr_NoError) {
        DNSServiceRefDeallocate(browse->browse);
        free(browse->type);
        free(browse->domain);
        free(browse);
        return NULL;
    }
    return browse;
}

void CKonnektDNSBrowseStop(CKonnektDNSBrowse browse) {
    if (browse == NULL) {
        return;
    }

    dispatch_async(CKonnektDNSQueue(), ^{
        // Every lookup that is still running is cancelled, and the list is
        // emptied, so nothing points at the browse after it is freed.
        struct CKonnektDNSLookup *lookup = browse->lookups;
        while (lookup != NULL) {
            struct CKonnektDNSLookup *next = lookup->next;
            if (lookup->query != NULL) {
                DNSServiceRefDeallocate(lookup->query);
            }
            free(lookup->host);
            free(lookup->txt);
            free(lookup->name);
            free(lookup);
            lookup = next;
        }
        browse->lookups = NULL;
        DNSServiceRefDeallocate(browse->browse);
        free(browse->type);
        free(browse->domain);
        free(browse);
    });
}
