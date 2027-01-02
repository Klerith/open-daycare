import { Resend } from 'resend';

const DEFAULT_FROM = 'OpenDayCare <onboarding@resend.dev>';

interface SendInvitationEmailParams {
  to: string;
  childName: string;
  staffName: string;
  code: string;
  activationUrl: string;
}

function escapeHtml(value: string): string {
  return value
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

export async function sendInvitationEmail({
  to,
  childName,
  staffName,
  code,
  activationUrl,
}: SendInvitationEmailParams): Promise<{ error: string | null }> {
  const apiKey = process.env.RESEND_API_KEY;

  if (!apiKey) {
    return { error: 'Falta configurar RESEND_API_KEY para enviar correos' };
  }

  const from = process.env.RESEND_FROM_EMAIL || DEFAULT_FROM;
  const safeChildName = escapeHtml(childName);
  const safeStaffName = escapeHtml(staffName);
  const safeCode = escapeHtml(code);
  const safeActivationUrl = escapeHtml(activationUrl);

  try {
    const resend = new Resend(apiKey);

    const { error } = await resend.emails.send({
      from,
      to,
      subject: `Te invitaron a seguir a ${childName} en OpenDayCare`,
      html: `
        <div style="margin:0;padding:32px 16px;background-color:#F6ECDF;font-family:'Nunito',-apple-system,BlinkMacSystemFont,'Segoe UI',Arial,sans-serif;color:#3F362E;">
          <div style="max-width:480px;margin:0 auto;background-color:#FBF4EC;border:1px solid #ECE0D0;border-radius:24px;overflow:hidden;">
            <div style="padding:22px 26px;border-bottom:1px solid #ECE0D0;">
              <div style="font-family:'Fredoka','Segoe UI',Arial,sans-serif;font-size:20px;font-weight:600;color:#3F362E;">OpenDayCare</div>
              <div style="font-size:13px;color:#A89A8B;margin-top:2px;">Invitación para seguir a ${safeChildName}</div>
            </div>
            <div style="padding:24px 26px 28px;">
              <h1 style="margin:0 0 14px;font-family:'Fredoka','Segoe UI',Arial,sans-serif;font-size:24px;font-weight:600;color:#3F362E;">¡Hola!</h1>
              <p style="margin:0 0 14px;font-size:15px;line-height:1.55;color:#3F362E;">
                <strong>${safeStaffName}</strong> te ha invitado a seguir a <strong>${safeChildName}</strong> en OpenDayCare.
              </p>
              <p style="margin:0 0 6px;font-size:15px;line-height:1.55;color:#3F362E;">
                Para crear tu cuenta y activar la invitación, usa este código:
              </p>
              <div style="background-color:#FBF1D6;border:1.5px dashed #E6D08A;border-radius:16px;padding:18px;text-align:center;margin:18px 0;">
                <div style="font-size:12px;font-weight:800;letter-spacing:.7px;color:#A88526;margin-bottom:8px;">CÓDIGO DE INVITACIÓN</div>
                <div style="font-family:'Fredoka','Segoe UI',Arial,sans-serif;font-size:34px;font-weight:600;letter-spacing:7px;color:#8A7234;">${safeCode}</div>
                <div style="font-size:13px;color:#A88526;margin-top:6px;">Vence en 7 días</div>
              </div>
              <p style="margin:0 0 14px;font-size:15px;line-height:1.55;color:#3F362E;">
                O activa tu cuenta directamente con este botón:
              </p>
              <div style="text-align:center;margin:0 0 20px;">
                <a href="${safeActivationUrl}" style="display:inline-block;background-color:#EE8164;color:#ffffff;font-size:15px;font-weight:800;text-decoration:none;padding:14px 26px;border-radius:14px;">
                  Activar mi cuenta
                </a>
              </div>
              <p style="margin:0 0 14px;font-size:13px;line-height:1.5;color:#94887B;">
                Si el botón no funciona, copia y pega este enlace:<br />
                <a href="${safeActivationUrl}" style="color:#C5503A;word-break:break-all;">${safeActivationUrl}</a>
              </p>
              <p style="margin:0;font-size:13px;line-height:1.5;color:#94887B;">
                Si no esperabas esta invitación, puedes ignorar este mensaje.
              </p>
            </div>
          </div>
        </div>
      `,
      text: `¡Hola! ${staffName} te ha invitado a seguir a ${childName} en OpenDayCare.\n\nUsa este código para crear tu cuenta: ${code} (vence en 7 días).\n\nO activa tu cuenta directamente en: ${activationUrl}\n\nSi no esperabas esta invitación, puedes ignorar este mensaje.`,
    });

    if (error) {
      return { error: error.message };
    }

    return { error: null };
  } catch (err) {
    return { error: err instanceof Error ? err.message : 'Error desconocido al enviar el correo' };
  }
}
