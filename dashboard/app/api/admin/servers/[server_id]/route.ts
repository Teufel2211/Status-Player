import { ok, serverError, unauthorized, forbidden, badRequest, notFound } from "@/lib/response"
import { getServiceClient } from "@/lib/supabase"
import { requireSession } from "@/lib/auth"
import { isFleetAdmin } from "@/lib/fleet-admin"
import { ModKillSwitchSchema, validatePathUuid } from "@/lib/validators"
import { writeAuditLog } from "@/lib/audit"

export const dynamic = "force-dynamic"

// Server-Kill-Switch: Status Player nur fuer diesen Server deaktivieren.
// Das Projekt-Konto darf jeden Server; ein Server-Owner nur den eigenen.
export async function PATCH(request: Request, props: { params: Promise<{ server_id: string }> }) {
  const params = await props.params;
  if (!validatePathUuid(params.server_id)) return badRequest()

  const session = requireSession(request)
  if (!session) return unauthorized()

  const sb = getServiceClient()
  const fleetAdmin = await isFleetAdmin(sb, session.sub)
  if (!fleetAdmin && session.role !== "owner") return forbidden("Kein Zugriff auf diese Aktion")

  let body: unknown
  try { body = await request.json() } catch { return badRequest() }

  const parsed = ModKillSwitchSchema.safeParse(body)
  if (!parsed.success) return badRequest()

  const { data: server, error } = await (sb as any)
    .from("servers")
    .select("id, owner_uuid")
    .eq("id", params.server_id)
    .maybeSingle()

  if (error) return serverError()
  if (!server) return notFound("Server nicht gefunden")
  // Projekt-Konto darf jeden Server; Server-Owner nur den eigenen.
  if (!fleetAdmin && server.owner_uuid !== session.sub) return notFound("Server nicht gefunden")

  const { error: updateError } = await (sb as any)
    .from("servers")
    .update({ mod_enabled: parsed.data.mod_enabled })
    .eq("id", params.server_id)

  if (updateError) return serverError()

  await writeAuditLog({
    server_id: params.server_id,
    action: parsed.data.mod_enabled ? "mod_enable" : "mod_disable",
    who_uuid: session.sub,
    details: { mod_enabled: parsed.data.mod_enabled },
  })

  return ok({ server_id: params.server_id, mod_enabled: parsed.data.mod_enabled })
}
