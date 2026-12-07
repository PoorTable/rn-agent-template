import React, { useState } from 'react';
import {
  ActivityIndicator,
  FlatList,
  KeyboardAvoidingView,
  Platform,
  Pressable,
  StyleSheet,
  Text,
  TextInput,
  View,
} from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import {
  MAX_NOTE_LENGTH,
  type NotesRepository,
} from '../../data/notesRepository';
import { spacing, useColors, type Colors } from '../../theme/theme';
import { useNotes } from './useNotes';

export function NotesScreen({ repository }: { repository: NotesRepository }) {
  const { state, actionError, add, remove, reload } = useNotes(repository);
  const [draft, setDraft] = useState('');
  const colors = useColors();
  const styles = makeStyles(colors);
  const insets = useSafeAreaInsets();

  const submit = async () => {
    if (await add(draft)) {
      setDraft('');
    }
  };

  return (
    <KeyboardAvoidingView
      style={[
        styles.root,
        { paddingTop: insets.top, paddingBottom: insets.bottom },
      ]}
      behavior={Platform.OS === 'ios' ? 'padding' : undefined}
    >
      <Text style={styles.title} accessibilityRole="header">
        Notes
      </Text>

      <View style={styles.composer}>
        <TextInput
          testID="note-input"
          style={styles.input}
          value={draft}
          onChangeText={setDraft}
          placeholder="Write a note"
          placeholderTextColor={colors.muted}
          maxLength={MAX_NOTE_LENGTH}
          returnKeyType="done"
          onSubmitEditing={submit}
          accessibilityLabel="New note"
        />
        <Pressable
          testID="add-note"
          style={({ pressed }) => [styles.addButton, pressed && styles.pressed]}
          onPress={submit}
          accessibilityRole="button"
          accessibilityLabel="Add note"
        >
          <Text style={styles.addText}>Add</Text>
        </Pressable>
      </View>
      {actionError ? (
        <Text testID="action-error" style={styles.error}>
          {actionError}
        </Text>
      ) : null}

      {state.status === 'loading' ? (
        <ActivityIndicator testID="notes-loading" style={styles.center} />
      ) : state.status === 'error' ? (
        <View style={styles.center}>
          <Text testID="notes-error" style={styles.error}>
            {state.message}
          </Text>
          <Pressable testID="retry" onPress={reload} accessibilityRole="button">
            <Text style={styles.link}>Try again</Text>
          </Pressable>
        </View>
      ) : (
        <FlatList
          testID="notes-list"
          keyboardShouldPersistTaps="handled"
          data={state.notes}
          keyExtractor={note => note.id}
          contentContainerStyle={styles.list}
          ListEmptyComponent={
            <Text testID="notes-empty" style={styles.muted}>
              No notes yet.
            </Text>
          }
          renderItem={({ item }) => (
            <View style={styles.row} testID={`note-${item.id}`}>
              <Text style={styles.noteText}>{item.text}</Text>
              <Pressable
                testID={`delete-${item.id}`}
                onPress={() => remove(item.id)}
                hitSlop={spacing.sm}
                accessibilityRole="button"
                accessibilityLabel={`Delete note: ${item.text}`}
              >
                <Text style={styles.delete}>Delete</Text>
              </Pressable>
            </View>
          )}
        />
      )}
    </KeyboardAvoidingView>
  );
}

const makeStyles = (c: Colors) =>
  StyleSheet.create({
    root: {
      flex: 1,
      backgroundColor: c.background,
      paddingHorizontal: spacing.md,
    },
    title: {
      fontSize: 28,
      fontWeight: '700',
      color: c.text,
      marginVertical: spacing.md,
    },
    composer: { flexDirection: 'row', gap: spacing.sm },
    input: {
      flex: 1,
      minHeight: 44,
      paddingHorizontal: spacing.md,
      borderRadius: 10,
      borderWidth: StyleSheet.hairlineWidth,
      borderColor: c.border,
      backgroundColor: c.surface,
      color: c.text,
    },
    addButton: {
      minHeight: 44,
      paddingHorizontal: spacing.md,
      borderRadius: 10,
      justifyContent: 'center',
      backgroundColor: c.primary,
    },
    pressed: { opacity: 0.7 },
    addText: { color: c.onPrimary, fontWeight: '600' },
    list: { paddingVertical: spacing.md, gap: spacing.sm },
    row: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: spacing.md,
      padding: spacing.md,
      borderRadius: 10,
      backgroundColor: c.surface,
    },
    noteText: { flex: 1, color: c.text, fontSize: 16 },
    delete: { color: c.danger },
    center: {
      flex: 1,
      alignItems: 'center',
      justifyContent: 'center',
      gap: spacing.sm,
    },
    error: { color: c.danger, marginTop: spacing.sm },
    link: { color: c.primary },
    muted: { color: c.muted, textAlign: 'center', marginTop: spacing.lg },
  });
