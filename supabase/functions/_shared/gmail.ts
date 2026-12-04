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
  });
  if (!token.ok) throw new Error(`token Google: HTTP ${token.status}`);
  const { access_token } = await token.json();

  const envio = await fetch("https://gmail.googleapis.com/gmail/v1/users/me/messages/send", {
    method: "POST",
    headers: { Authorization: `Bearer ${access_token}`, "Content-Type": "application/json" },
    body: JSON.stringify({ raw }),
  });
  if (!envio.ok) throw new Error(`Gmail: HTTP ${envio.status}`);
}
