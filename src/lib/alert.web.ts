// React Native's Alert does nothing on web, which is what the Windows app shows:
// there the messages are drawn by <AlertHost />.
import type { AlertButton } from 'react-native';

export type AlertMessage = { title: string; message?: string; buttons: AlertButton[] };

let queue: AlertMessage[] = [];
const listeners = new Set<() => void>();
const changed = () => listeners.forEach((l) => l());

export const Alert = {
  alert(title: string, message?: string, buttons?: AlertButton[]) {
    queue = [...queue, { title, message, buttons: buttons?.length ? buttons : [{ text: 'OK' }] }];
    changed();
  },
};

export const currentAlert = () => queue[0];

export function subscribeAlerts(listener: () => void) {
  listeners.add(listener);
  return () => void listeners.delete(listener);
}

export function closeAlert(button?: AlertButton) {
  queue = queue.slice(1);
  changed();
  button?.onPress?.();
}
