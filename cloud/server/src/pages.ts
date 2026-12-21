import type { Provider } from './providers';

type Texts = Record<
  | 'back' | 'backBody' | 'open' | 'error' | 'errorBody' | 'home' | 'homeBody' | 'del' | 'delBody' | 'delKeep'
  | 'with' | 'sure' | 'sureBody' | 'yes' | 'done' | 'doneBody' | 'privacy',
  string
>;

const TEXTS: Record<string, Texts> = {
  it: {
    back: 'Accesso fatto', backBody: 'Torna a Retrodex per continuare. Puoi chiudere questa pagina.', open: 'Torna a Retrodex',
    error: 'Qualcosa non ha funzionato', errorBody: 'Chiudi questa pagina e riprova da Retrodex.',
    home: 'Retrodex', homeBody: 'Qui vivono le copie dei salvataggi di chi ha scelto di accedere.',
    del: 'Elimina il tuo account Retrodex', delBody: 'Accedi come fai nell\'app. Poi ti chiediamo conferma e cancelliamo subito e per sempre l\'account, l\'e-mail e tutti i salvataggi nel cloud, versioni precedenti comprese.',
    delKeep: 'I salvataggi sui tuoi dispositivi restano dove sono.', with: 'Continua con', sure: 'Eliminare questo account?',
    sureBody: 'Non si può annullare.', yes: 'Elimina account', done: 'Account eliminato', doneBody: 'Nel cloud non è rimasto niente.', privacy: 'Informativa sulla privacy',
  },
  en: {
    back: 'You are signed in', backBody: 'Go back to Retrodex to continue. You can close this page.', open: 'Back to Retrodex',
    error: 'Something went wrong', errorBody: 'Close this page and try again from Retrodex.',
    home: 'Retrodex', homeBody: 'This is where the save copies of players who chose to sign in live.',
    del: 'Delete your Retrodex account', delBody: 'Sign in as you do in the app. We then ask you to confirm and delete at once, and for good, the account, the e-mail and every save in the cloud, previous versions included.',
    delKeep: 'The saves on your devices stay where they are.', with: 'Continue with', sure: 'Delete this account?',
    sureBody: 'This cannot be undone.', yes: 'Delete account', done: 'Account deleted', doneBody: 'Nothing is left in the cloud.', privacy: 'Privacy policy',
  },
  es: {
    back: 'Has iniciado sesión', backBody: 'Vuelve a Retrodex para continuar. Puedes cerrar esta página.', open: 'Volver a Retrodex',
    error: 'Algo no ha funcionado', errorBody: 'Cierra esta página e inténtalo de nuevo desde Retrodex.',
    home: 'Retrodex', homeBody: 'Aquí están las copias de las partidas de quien ha elegido iniciar sesión.',
    del: 'Elimina tu cuenta de Retrodex', delBody: 'Inicia sesión como en la app. Después te pedimos confirmación y borramos al momento y para siempre la cuenta, el correo y todas las partidas de la nube, incluidas las versiones anteriores.',
    delKeep: 'Las partidas de tus dispositivos se quedan donde están.', with: 'Continuar con', sure: '¿Eliminar esta cuenta?',
    sureBody: 'No se puede deshacer.', yes: 'Eliminar cuenta', done: 'Cuenta eliminada', doneBody: 'No queda nada en la nube.', privacy: 'Política de privacidad',
  },
  fr: {
    back: 'Connexion réussie', backBody: 'Retourne dans Retrodex pour continuer. Tu peux fermer cette page.', open: 'Retour à Retrodex',
    error: 'Quelque chose n\'a pas fonctionné', errorBody: 'Ferme cette page et réessaie depuis Retrodex.',
    home: 'Retrodex', homeBody: 'Ici se trouvent les copies des sauvegardes de ceux qui ont choisi de se connecter.',
    del: 'Supprimer ton compte Retrodex', delBody: 'Connecte-toi comme dans l\'app. Nous demandons ensuite confirmation et supprimons aussitôt et pour toujours le compte, l\'e-mail et toutes les sauvegardes du cloud, versions précédentes comprises.',
    delKeep: 'Les sauvegardes sur tes appareils restent où elles sont.', with: 'Continuer avec', sure: 'Supprimer ce compte ?',
    sureBody: 'C\'est irréversible.', yes: 'Supprimer le compte', done: 'Compte supprimé', doneBody: 'Il ne reste rien dans le cloud.', privacy: 'Politique de confidentialité',
  },
};

const T = (l: string) => TEXTS[l] ?? TEXTS.en;
const esc = (s: string) => s.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

function page(l: string, title: string, inner: string): { body: string } {
  return {
    body: `<!DOCTYPE html><html lang="${TEXTS[l] ? l : 'en'}"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><meta name="robots" content="noindex"><title>Retrodex</title><style nonce="%NONCE%">
body{margin:0;min-height:100vh;display:grid;place-items:center;background:#0F0A24;color:#fff;font:17px/1.5 system-ui,sans-serif}
main{max-width:420px;padding:24px;text-align:center}h1{font-size:24px;line-height:1.25}p{color:#B9B0E0}
a,button{display:block;box-sizing:border-box;width:100%;margin:12px 0;padding:14px;border:0;border-radius:14px;background:#7CFFC4;color:#160B3A;font:700 17px system-ui,sans-serif;text-decoration:none;cursor:pointer}
.red{background:#FF7A8A}</style><main><h1>${esc(title)}</h1>${inner}</main></html>`,
  };
}

const p = (text: string) => `<p>${esc(text)}</p>`;

export const homePage = (l: string) =>
  page(l, T(l).home, `${p(T(l).homeBody)}<p><a href="/privacy">${esc(T(l).privacy)}</a><a href="/account/delete">${esc(T(l).del)}</a></p>`);
export const errorPage = (l: string) => page(l, T(l).error, p(T(l).errorBody));
export const donePage = (l: string) => page(l, T(l).done, p(T(l).doneBody) + p(T(l).delKeep));

/** Goes back to the app by itself; the button is for browsers that want a tap. */
export const returnPage = (l: string, to: string) =>
  page(
    l,
    T(l).back,
    `${p(T(l).backBody)}<a id="go" href="${esc(to)}">${esc(T(l).open)}</a><script nonce="%NONCE%">location.replace(document.getElementById('go').href)</script>`
  );

const NAMES: Record<Provider, string> = { google: 'Google', apple: 'Apple', dev: 'Test' };

export const deletePage = (l: string, on: Provider[]) =>
  page(
    l,
    T(l).del,
    p(T(l).delBody) +
      p(T(l).delKeep) +
      on.map((x) => `<a href="/account/delete/start?provider=${x}">${esc(T(l).with)} ${NAMES[x]}</a>`).join('')
  );

export const confirmDeletePage = (l: string, email: string | null, proof: string) =>
  page(
    l,
    T(l).sure,
    `${email ? p(email) : ''}${p(T(l).sureBody)}${p(T(l).delKeep)}<form method="post" action="/account/delete"><input type="hidden" name="proof" value="${esc(proof)}"><button class="red">${esc(T(l).yes)}</button></form>`
  );
