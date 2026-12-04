// Envio de e-mail pela Gmail API, com refresh token da conta institucional.

export async function enviarGmail(raw: string): Promise<void> {
  const token = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      client_id: Deno.env.get("GOOGLE_CLIENT_ID") ?? "",
      client_secret: Deno.env.get("GOOGLE_CLIENT_SECRET") ?? "",
      refresh_token: Deno.env.get("GMAIL_REFRESH_TOKEN") ?? "",
      grant_type: "refresh_token",
    }),
    signal: AbortSignal.timeout(10000),
  });
  const dadosToken = await token.json().catch(() => ({}));
  if (!token.ok) throw new Error(`token Google: HTTP ${token.status} ${dadosToken?.error ?? "sem detalhe"}`);
  const access_token = dadosToken?.access_token;
  if (!access_token) throw new Error("token Google: resposta sem access_token");

  const envio = await fetch("https://gmail.googleapis.com/gmail/v1/users/me/messages/send", {
    method: "POST",
    headers: { Authorization: `Bearer ${access_token}`, "Content-Type": "application/json" },
    body: JSON.stringify({ raw }),
    signal: AbortSignal.timeout(10000),
  });
  if (!envio.ok) {
    const dados = await envio.json().catch(() => ({}));
    throw new Error(`Gmail: HTTP ${envio.status} ${dados?.error?.status ?? ""} ${dados?.error?.message ?? ""}`.trim());
  }
}
