// Sentry 11 collects more data by default than Sentry 10 did. Keep v10's
// restrictive defaults and never send Status Player auth headers to Sentry.

const SECRET_HEADERS = /^(authorization|cookie|x-api-key|x-sync-code|x-mod-attest)$/i
const HEADER_DENY = [
  "authorization",
  "cookie",
  "x-api-key",
  "x-sync-code",
  "x-mod-attest",
  "forwarded",
  "-ip",
  "remote-",
  "via",
  "-user",
]
const IP_DENY = ["forwarded", "-ip", "remote-", "via", "-user"]

export const restrictiveDataCollection = {
  userInfo: false,
  cookies: false,
  httpHeaders: { request: { deny: HEADER_DENY }, response: { deny: HEADER_DENY } },
  httpBodies: [],
  urlQueryParams: { deny: IP_DENY },
  genAI: { inputs: false, outputs: false },
  databaseQueryData: false,
  graphQL: { document: false, variables: false },
  mcp: { inputs: false, outputs: false },
}

type EventWithHeaders = { request?: { headers?: Record<string, unknown> } }
type SpanWithAttributes = { attributes: Record<string, unknown> }

export function scrubEventHeaders<T extends EventWithHeaders>(event: T): T {
  const headers = event.request?.headers
  if (headers) {
    for (const key of Object.keys(headers)) {
      if (SECRET_HEADERS.test(key)) headers[key] = "[redacted]"
    }
  }
  return event
}

// Streamed spans carry headers as attributes (http.request.header.*); the old
// beforeSendTransaction hook no longer runs in Sentry 11.
export function scrubSpanHeaders<T extends SpanWithAttributes>(span: T): T {
  for (const key of Object.keys(span.attributes)) {
    const header = key.split(".").pop() ?? ""
    if (SECRET_HEADERS.test(header)) span.attributes[key] = "[redacted]"
  }
  return span
}
