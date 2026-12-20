import { ok, serverError, unauthorized, badRequest } from "@/lib/response"
import { getServiceClient } from "@/lib/supabase"
import { requireApiKey } from "@/lib/auth"
import { validatePathUuid } from "@/lib/validators"


export const dynamic = "force-dynamic"

export async function GET(
  request: Request,
  props: { params: Promise<{ server_id: string; uuid: string }> }
) {
  const params = await props.params;
  if (!validatePathUuid(params.server_id) || !validatePathUuid(params.uuid)) return badRequest()

  const authed = await requireApiKey(request, "check", params.server_id)
  if (!authed) return unauthorized()

  const { searchParams } = new URL(request.url)
  const sinceRaw = searchParams.get("since")
  const since = sinceRaw && !isNaN(Date.parse(sinceRaw)) ? sinceRaw : null

  const sb = getServiceClient()
  let query = (sb as any)
    .from("players")
    .select("*")
    .eq("server_id", params.server_id)
    .eq("uuid", params.uuid)

  if (since) query = query.gte("updated_at", since)

  const { data, error } = await query.maybeSingle()
  if (error) return serverError()

  return ok(data ?? null)
}
