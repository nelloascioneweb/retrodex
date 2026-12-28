import { useEffect, useRef, useState } from 'react';
import { useTranslation } from 'react-i18next';
import {
  AccessibilityInfo,
  KeyboardAvoidingView,
  Modal,
  Platform,
  Pressable,
  ScrollView,
  StyleSheet,
  Switch,
  Text,
  TextInput,
  View,
} from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';

import { type InstalledGame, readCheats, writeCheats } from '../../modules/retrodex-engine';

import { Button } from '@/components/button';
import { Colors, Fonts, Radius, Spacing } from '@/constants/theme';
import { type Cheat, checkCode, type CheatList, MAX_LINES, MAX_NAME, parseCheats, writeCheats as listText } from '@/lib/cheats/core';

const CONSOLES: Record<string, string> = { gba: 'GBA', gb: 'GB', gbc: 'GBC', nds: 'DS' };
const KINDS = { ar: 'Action Replay', arGs: 'Action Replay / GameShark', cb: 'CodeBreaker', gs: 'GameShark', gg: 'Game Genie' };
const SAMPLES: Record<string, string> = {
  gba: 'XXXXXXXX XXXXXXXX\nXXXXXXXX XXXX',
  nds: 'XXXXXXXX XXXXXXXX',
  gb: 'XXXXXXXX\nXXX-XXX-XXX',
};

type Form = { index: number | null; name: string; code: string };
type Props = { game: InstalledGame; onClose: () => void };

/**
 * The cheats of a GBA, GB or DS game: the player pastes the codes, Retrodex has
 * none. In the game they are only turned on and off, from its menu.
 */
export function CheatsPage({ game, onClose }: Props) {
  const { t } = useTranslation();
  const insets = useSafeAreaInsets();
  const [list, setList] = useState<CheatList | null>(null);
  const [form, setForm] = useState<Form | null>(null);
  const [asking, setAsking] = useState<number | null>(null);
  const [said, setSaid] = useState<{ text: string; bad?: boolean } | null>(null);
  const busy = useRef(false);
  const system = game.system ?? 'gba';

  const say = (text: string, bad = false) => {
    setSaid({ text, bad });
    AccessibilityInfo.announceForAccessibility(text);
  };

  useEffect(() => {
    let here = true;
    readCheats(game.path)
      .then((text) => here && setList(parseCheats(text)))
      // Never an empty list over one that is only unreadable now.
      .catch((e: Error) => here && setSaid({ text: t('cheats.error', { message: e.message }), bad: true }));
    return () => {
      here = false;
    };
  }, [game.path, t]);

  /** On the disk first: what is shown is what the game will find. */
  const keep = async (change: (now: CheatList) => CheatList, done: string | null, copyFirst = false): Promise<boolean> => {
    if (busy.current) return false;
    busy.current = true;
    try {
      // Again from the file: a game open on the computer may have turned some on or off.
      const text = listText(change(parseCheats(await readCheats(game.path))));
      await writeCheats(game.path, text, copyFirst);
      setList(parseCheats(text));
      if (done) say(done);
      else setSaid(null);
      return true;
    } catch (e) {
      say(t('cheats.error', { message: (e as Error).message }), true);
      return false;
    } finally {
      busy.current = false;
    }
  };

  const same = (a: Cheat | undefined, b: Cheat) => a?.name === b.name && a.code === b.code;
  /** The list on the disk with a change to the cheat shown at [index], if it is still that one. */
  const change = (index: number, make: (c: Cheat) => Cheat[]) => {
    const shown = list!.cheats[index];
    return (now: CheatList): CheatList => {
      const at = same(now.cheats[index], shown) ? index : now.cheats.findIndex((c) => same(c, shown));
      return { ...now, cheats: now.cheats.flatMap((c, i) => (i === at ? make(c) : [c])) };
    };
  };

  const turn = (index: number, on: boolean) => {
    if (on && !list?.accepted) setAsking(index);
    else void keep(change(index, (c) => [{ ...c, on }]), null);
  };
  const accept = async () => {
    const index = asking!;
    const turned = change(index, (c) => [{ ...c, on: true }]);
    setAsking(null);
    await keep((now) => ({ ...turned(now), accepted: true }), t('cheats.copied'), true);
  };

  const check = form ? checkCode(form.code, system) : null;
  const save = async () => {
    if (!form || !check?.ok) return;
    const { index } = form;
    const name = form.name.trim() || t('cheats.unnamed', { number: (index ?? list!.cheats.length) + 1 });
    const ok =
      index === null
        ? await keep((now) => ({ ...now, cheats: [...now.cheats, { name, code: check.code, on: false }] }), t('cheats.added'))
        : await keep(change(index, (c) => [{ ...c, name, code: check.code }]), t('cheats.saved'));
    if (ok) setForm(null);
  };
  const remove = async () => {
    if (form?.index == null) return;
    if (await keep(change(form.index, () => []), t('cheats.deleted'))) setForm(null);
  };

  const back = () => {
    if (asking !== null) setAsking(null);
    else if (form) {
      setForm(null);
      setSaid(null);
    } else onClose();
  };
  const open = (next: Form) => {
    setSaid(null);
    setForm(next);
  };

  const cheats = list?.cheats ?? [];
  const message = !check
    ? null
    : check.ok
      ? t('cheats.recognised', { kind: check.kinds.map((k) => KINDS[k]).join(', '), count: check.lines })
      : check.reason === 'line'
        ? t('cheats.badLine', { line: check.line, console: CONSOLES[system] })
        : check.reason === 'long'
          ? t('cheats.tooLong', { max: MAX_LINES })
          : t('cheats.paste');

  return (
    <Modal visible animationType="slide" onRequestClose={back} statusBarTranslucent navigationBarTranslucent>
      <KeyboardAvoidingView style={styles.page} behavior={Platform.OS === 'web' ? undefined : 'padding'}>
        <View style={[styles.header, { paddingTop: insets.top + Spacing.md }]}>
          <Pressable
            accessibilityRole="button"
            accessibilityLabel={t('cheats.back')}
            onPress={back}
            hitSlop={8}
            style={({ pressed }) => [styles.back, pressed && styles.pressed]}>
            <Text style={styles.backLabel}>‹</Text>
          </Pressable>
          <View style={styles.flex}>
            <Text style={styles.title} accessibilityRole="header">
              {t(!form ? 'cheats.title' : form.index === null ? 'cheats.new' : 'cheats.edit')}
            </Text>
            <Text style={styles.game} numberOfLines={1}>
              {game.title}
            </Text>
          </View>
        </View>

        <ScrollView
          style={styles.flex}
          contentContainerStyle={[styles.content, { paddingBottom: insets.bottom + Spacing.lg }]}
          keyboardShouldPersistTaps="handled">
          {said && <Text style={[styles.said, said.bad && styles.bad]}>{said.text}</Text>}

          {!form && list && (
            <>
              {cheats.length === 0 && (
                <View style={styles.empty}>
                  <Text style={styles.emptyTitle}>{t('cheats.none')}</Text>
                  <Text style={styles.note}>{t('cheats.noneText')}</Text>
                </View>
              )}
              {cheats.map((cheat, index) => (
                <View key={index} style={[styles.row, cheat.on && styles.rowOn]}>
                  <Pressable
                    accessibilityRole="button"
                    accessibilityLabel={`${t('cheats.edit')}: ${cheat.name}`}
                    onPress={() => open({ index, name: cheat.name, code: cheat.code })}
                    style={({ pressed }) => [styles.rowText, pressed && styles.pressed]}>
                    <Text style={styles.name} numberOfLines={2}>
                      {cheat.name}
                    </Text>
                    <Text style={styles.code} numberOfLines={1}>
                      {cheat.code.split('\n')[0]}
                      {cheat.code.includes('\n') ? ' …' : ''}
                    </Text>
                  </Pressable>
                  <Switch
                    accessibilityLabel={cheat.name}
                    value={cheat.on}
                    onValueChange={(on) => turn(index, on)}
                    trackColor={{ false: Colors.border, true: Colors.primary }}
                    thumbColor={cheat.on ? Colors.accent : Colors.textSecondary}
                  />
                </View>
              ))}
              <Button label={t('cheats.add')} onPress={() => open({ index: null, name: '', code: '' })} />
              {cheats.filter((c) => c.on).length > 1 && (
                <Button
                  label={t('cheats.allOff')}
                  variant="secondary"
                  onPress={() =>
                    void keep((now) => ({ ...now, cheats: now.cheats.map((c) => ({ ...c, on: false })) }), t('cheats.allOffDone'))
                  }
                />
              )}
              {cheats.length > 0 && <Text style={styles.note}>{t('cheats.note')}</Text>}
            </>
          )}

          {form && (
            <>
              <Text style={styles.label}>{t('cheats.name')}</Text>
              <TextInput
                accessibilityLabel={t('cheats.name')}
                value={form.name}
                onChangeText={(name) => setForm({ ...form, name })}
                maxLength={MAX_NAME}
                placeholder={t('cheats.nameSample')}
                placeholderTextColor={Colors.textMuted}
                selectionColor={Colors.accent}
                style={styles.input}
              />
              <Text style={styles.label}>{t('cheats.code')}</Text>
              <TextInput
                accessibilityLabel={t('cheats.code')}
                value={form.code}
                onChangeText={(code) => setForm({ ...form, code })}
                multiline
                autoCorrect={false}
                autoCapitalize="characters"
                spellCheck={false}
                placeholder={SAMPLES[system] ?? SAMPLES.gb}
                placeholderTextColor={Colors.textMuted}
                selectionColor={Colors.accent}
                style={[styles.input, styles.codeInput]}
              />
              <Text style={[styles.message, check?.ok && styles.good, check && !check.ok && check.reason !== 'empty' && styles.bad]}>
                {message}
              </Text>
              <Text style={styles.note}>{t('cheats.master')}</Text>
              <Button label={t('cheats.save')} disabled={!check?.ok} onPress={() => void save()} />
              {form.index !== null && (
                <Pressable accessibilityRole="button" onPress={() => void remove()} style={({ pressed }) => [styles.delete, pressed && styles.pressed]}>
                  <Text style={styles.deleteLabel}>{t('cheats.delete')}</Text>
                </Pressable>
              )}
            </>
          )}
        </ScrollView>

        {asking !== null && (
          <View style={styles.veil} accessibilityViewIsModal>
            <ScrollView contentContainerStyle={styles.veilInner} alwaysBounceVertical={false}>
              <View style={styles.box}>
                <Text style={styles.boxTitle}>{t('cheats.warnTitle')}</Text>
                <Text style={styles.boxText}>{t('cheats.warnText')}</Text>
                <Text style={styles.boxText}>{t('cheats.warnHack')}</Text>
                <Button label={t('cheats.warnGo')} onPress={() => void accept()} />
                <Button label={t('library.cancel')} variant="secondary" onPress={() => setAsking(null)} />
              </View>
            </ScrollView>
          </View>
        )}
      </KeyboardAvoidingView>
    </Modal>
  );
}

const styles = StyleSheet.create({
  page: { flex: 1, backgroundColor: Colors.background },
  flex: { flex: 1 },
  pressed: { opacity: 0.7 },
  header: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: Spacing.md,
    width: '100%',
    maxWidth: 560,
    alignSelf: 'center',
    paddingHorizontal: Spacing.md,
    paddingBottom: Spacing.md,
  },
  back: {
    width: 44,
    height: 44,
    borderRadius: Radius.md,
    alignItems: 'center',
    justifyContent: 'center',
    backgroundColor: Colors.surfaceRaised,
  },
  backLabel: { color: Colors.text, fontSize: 28, lineHeight: 32 },
  title: { color: Colors.text, fontFamily: Fonts.labelBold, fontSize: 20 },
  game: { color: Colors.textSecondary, fontSize: 13 },
  content: { width: '100%', maxWidth: 560, alignSelf: 'center', paddingHorizontal: Spacing.md, gap: Spacing.md },
  said: { color: Colors.accent, fontSize: 14, lineHeight: 20 },
  empty: { backgroundColor: Colors.surface, borderRadius: Radius.md, padding: Spacing.md, gap: Spacing.sm },
  emptyTitle: { color: Colors.text, fontFamily: Fonts.labelBold, fontSize: 16 },
  note: { color: Colors.textSecondary, fontSize: 13, lineHeight: 19 },
  row: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: Spacing.sm,
    backgroundColor: Colors.surface,
    borderRadius: Radius.md,
    borderWidth: 1,
    borderColor: Colors.border,
    paddingRight: Spacing.md,
  },
  rowOn: { borderColor: Colors.accent },
  rowText: { flex: 1, padding: Spacing.md, gap: 2 },
  name: { color: Colors.text, fontSize: 16, fontWeight: '600' },
  code: { color: Colors.textSecondary, fontSize: 13, fontFamily: Platform.select({ ios: 'Menlo', default: 'monospace' }) },
  label: { color: Colors.text, fontFamily: Fonts.labelBold, fontSize: 14, marginBottom: -Spacing.sm },
  input: {
    color: Colors.text,
    fontSize: 16,
    borderWidth: 1,
    borderColor: Colors.border,
    borderRadius: Radius.md,
    paddingHorizontal: Spacing.md,
    paddingVertical: 10,
    backgroundColor: Colors.surface,
  },
  codeInput: { height: 150, textAlignVertical: 'top', fontFamily: Platform.select({ ios: 'Menlo', default: 'monospace' }) },
  message: { color: Colors.textSecondary, fontSize: 14, lineHeight: 20 },
  good: { color: Colors.accent },
  bad: { color: '#FF7A8A' },
  delete: { alignItems: 'center', paddingVertical: Spacing.md },
  deleteLabel: { color: '#FF7A8A', fontSize: 16, fontWeight: '600' },
  veil: { ...StyleSheet.absoluteFill, backgroundColor: 'rgba(7,5,26,0.8)' },
  veilInner: { flexGrow: 1, justifyContent: 'center', padding: Spacing.lg },
  box: {
    width: '100%',
    maxWidth: 440,
    alignSelf: 'center',
    backgroundColor: Colors.surface,
    borderRadius: Radius.lg,
    borderWidth: 2,
    borderColor: Colors.primary,
    padding: Spacing.lg,
    gap: Spacing.md,
  },
  boxTitle: { color: Colors.text, fontFamily: Fonts.labelBold, fontSize: 18 },
  boxText: { color: Colors.textSecondary, fontSize: 14, lineHeight: 20 },
});
