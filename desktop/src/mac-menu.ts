/** The menu at the top of a Mac's screen: only what a Mac user expects, in the app's languages. */
import { Menu } from 'electron';

const TEXT: Record<string, string[]> = {
  it: ['Informazioni su Retrodex', 'Nascondi Retrodex', 'Nascondi altre', 'Esci da Retrodex', 'Modifica', 'Taglia', 'Copia', 'Incolla', 'Seleziona tutto', 'Finestra', 'Contrai', 'A tutto schermo', 'Chiudi'],
  en: ['About Retrodex', 'Hide Retrodex', 'Hide Others', 'Quit Retrodex', 'Edit', 'Cut', 'Copy', 'Paste', 'Select All', 'Window', 'Minimize', 'Full Screen', 'Close'],
  es: ['Acerca de Retrodex', 'Ocultar Retrodex', 'Ocultar otros', 'Salir de Retrodex', 'Edición', 'Cortar', 'Copiar', 'Pegar', 'Seleccionar todo', 'Ventana', 'Minimizar', 'Pantalla completa', 'Cerrar'],
  fr: ['À propos de Retrodex', 'Masquer Retrodex', 'Masquer les autres', 'Quitter Retrodex', 'Édition', 'Couper', 'Copier', 'Coller', 'Tout sélectionner', 'Fenêtre', 'Réduire', 'Plein écran', 'Fermer'],
};

export function macMenu(language: string): Menu {
  const [about, hide, others, quit, edit, cut, copy, paste, selectAll, window, minimize, full, close] =
    TEXT[language.slice(0, 2)] ?? TEXT.en;
  return Menu.buildFromTemplate([
    {
      label: 'Retrodex',
      submenu: [
        { role: 'about', label: about },
        { type: 'separator' },
        { role: 'hide', label: hide },
        { role: 'hideOthers', label: others },
        { type: 'separator' },
        { role: 'quit', label: quit },
      ],
    },
    {
      label: edit,
      submenu: [
        { role: 'cut', label: cut },
        { role: 'copy', label: copy },
        { role: 'paste', label: paste },
        { role: 'selectAll', label: selectAll },
      ],
    },
    {
      label: window,
      submenu: [
        { role: 'minimize', label: minimize },
        { role: 'togglefullscreen', label: full },
        { role: 'close', label: close },
      ],
    },
  ]);
}
