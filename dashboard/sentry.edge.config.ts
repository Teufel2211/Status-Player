import * as Sentry from "@sentry/nextjs"
import { restrictiveDataCollection, scrubEventHeaders, scrubSpanHeaders } from "./sentry-privacy"

Sentry.init({
  dsn: process.env.SENTRY_DSN ?? "",
  tracesSampleRate: 0.1,
  environment: process.env.NODE_ENV ?? "development",
  enabled: !!process.env.SENTRY_DSN,
  dataCollection: restrictiveDataCollection,
  beforeSend: scrubEventHeaders,
  beforeSendSpan: scrubSpanHeaders,
})
