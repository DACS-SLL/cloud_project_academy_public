// Worker administrativo. Nunca se invoca desde el navegador de un usuario.
const serverUrl = Deno.env.get('SUPABASE_URL') ?? ''
const serverKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''
const reply = (status: number, value: unknown) => new Response(JSON.stringify(value), { status, headers: { 'Content-Type': 'application/json' } })
async function rpc(name: string, data: unknown) {
  const response = await fetch(`${serverUrl}/rest/v1/rpc/${name}`, { method: 'POST', headers: { apikey: serverKey, Authorization: `Bearer ${serverKey}`, 'Content-Type': 'application/json' }, body: JSON.stringify(data), signal: AbortSignal.timeout(15000) })
  if (!response.ok) throw new Error(`RPC_${response.status}`)
  const text = await response.text()
  return text ? JSON.parse(text) : null
}
Deno.serve(async (request) => {
  if (!serverKey || !serverUrl) return reply(500, { error: 'SERVER_CONFIG_MISSING' })
  const authorization = request.headers.get('Authorization') ?? ''
  if (!authorization.startsWith('Bearer ')) return reply(401, { error: 'UNAUTHORIZED' })
  const callerKey = authorization.slice(7)
  if (callerKey !== serverKey) {
    // JWT service_role válidos pueden tener distinta fecha de emisión.
    // La lectura de una tabla exclusiva de service_role revalida firma y rol
    // en PostgREST: no se confía únicamente en un payload decodificado.
    try {
      const payload = JSON.parse(atob(callerKey.split('.')[1].replace(/-/g, '+').replace(/_/g, '/')))
      if (payload.role !== 'service_role') return reply(401, { error: 'UNAUTHORIZED' })
      const probe = await fetch(`${serverUrl}/rest/v1/voucher_cleanup_jobs?select=voucher_path&limit=0`, { headers: { apikey: callerKey, Authorization: authorization }, signal: AbortSignal.timeout(10000) })
      if (!probe.ok) return reply(401, { error: 'UNAUTHORIZED' })
    } catch { return reply(401, { error: 'UNAUTHORIZED' }) }
  }
  if (request.method !== 'POST') return reply(405, { error: 'METHOD_NOT_ALLOWED' })
  let body: { dry_run?: boolean; limit?: number }
  try { body = await request.json() } catch { return reply(400, { error: 'INVALID_BODY' }) }
  if (!body || typeof body !== 'object' || Array.isArray(body) || (body.dry_run !== undefined && typeof body.dry_run !== 'boolean') || (body.limit !== undefined && (!Number.isInteger(body.limit) || body.limit < 1 || body.limit > 100))) return reply(400, { error: 'INVALID_OPTIONS' })
  const dryRun = body.dry_run ?? true
  let deleted = 0, failed = 0
  const runId = crypto.randomUUID()
  const logRun = async (values: Record<string, unknown>, update = false) => {
    const response = await fetch(`${serverUrl}/rest/v1/voucher_cleanup_runs${update ? `?id=eq.${runId}` : ''}`, { method: update ? 'PATCH' : 'POST', headers: { apikey: serverKey, Authorization: `Bearer ${serverKey}`, 'Content-Type': 'application/json' }, body: JSON.stringify(update ? values : { id: runId, ...values }), signal: AbortSignal.timeout(10000) })
    if (!response.ok) throw new Error('AUDIT_FAILED')
  }
  try {
    await logRun({ status: 'running' })
    const candidates = await rpc('claim_voucher_cleanup', { p_dry_run: dryRun, p_limit: body.limit ?? 50 }) as { voucher_path: string }[]
    if (dryRun) { await logRun({ status: 'dry_run', eligible: candidates.length, finished_at: new Date().toISOString() }, true); return reply(200, { dry_run: true, eligible: candidates.length, deleted: 0 }) }
    for (const candidate of candidates) {
      try {
        const response = await fetch(`${serverUrl}/storage/v1/object/vouchers`, { method: 'DELETE', headers: { apikey: serverKey, Authorization: `Bearer ${serverKey}`, 'Content-Type': 'application/json' }, body: JSON.stringify({ prefixes: [candidate.voucher_path] }), signal: AbortSignal.timeout(15000) })
        // Solo Storage API elimina también el contenido del objeto.
        if (!response.ok) throw new Error(`STORAGE_${response.status}`)
        await rpc('finish_voucher_cleanup', { p_path: candidate.voucher_path, p_success: true, p_error: null })
        deleted++
      } catch {
        failed++
        await rpc('finish_voucher_cleanup', { p_path: candidate.voucher_path, p_success: false, p_error: 'No se pudo completar la eliminación; se reintentará.' })
      }
    }
    await logRun({ status: failed ? 'failed' : 'complete', eligible: candidates.length, deleted, failed, finished_at: new Date().toISOString() }, true)
    return reply(failed ? 500 : 200, { dry_run: false, eligible: candidates.length, deleted, failed })
  } catch { try { await logRun({ status: 'failed', deleted, failed, finished_at: new Date().toISOString() }, true) } catch { /* The HTTP failure remains visible to the caller. */ } return reply(500, { error: 'CLEANUP_FAILED', deleted, failed }) }
})
