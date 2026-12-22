package com.mkxpz.launcher;

import android.content.ContentResolver;
import android.content.Context;
import android.database.Cursor;
import android.net.Uri;
import android.provider.DocumentsContract;
import android.provider.OpenableColumns;
import android.util.Log;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

import org.json.JSONObject;

import io.github.nelloascioneweb.retrodex.engine.CloudSaves;
import io.github.nelloascioneweb.retrodex.engine.GameSaves;

/**
 * Imports and exports RPG Maker save files ({@code .rxdata}, {@code .rvdata}
 * and {@code .rvdata2}) between the game and user-chosen storage via the
 * Storage Access Framework.
 *
 * <p>Save files can end up in more than one place: the standard RPG Maker
 * {@code save_data} writes relative to the game's working directory (the game
 * folder), while games that use mkxp's {@code System.data_directory} write to
 * the app's private data directory. To be safe both locations are searched on
 * export and written to on import. Subdirectories are searched too (some games
 * keep saves in a subfolder), but the game's own {@code Data/} folder is
 * skipped so game assets are never mistaken for saves.</p>
 */
public final class SaveTransfer
{
    private static final String TAG = "mkxp-z[SaveTransfer]";

    private static final String[] SAVE_EXTENSIONS = { ".rxdata", ".rvdata", ".rvdata2" };

    private static final String SAVE_MIME = "application/octet-stream";

    private static final int BUFFER_SIZE = 64 * 1024;

    private SaveTransfer() { }

    /**
     * @return true when {@code name} looks like a save file name.
     */
    public static boolean isSaveFileName(String name)
    {
        if (name == null)
            return false;

        String lower = name.toLowerCase();
        for (String ext : SAVE_EXTENSIONS) {
            if (lower.endsWith(ext))
                return true;
        }
        return false;
    }

    /**
     * Collects save files from every candidate root, deduplicated by file name.
     */
    public static List<File> findSaveFiles(File[] roots)
    {
        Map<String, File> unique = new LinkedHashMap<>();

        if (roots != null) {
            for (File root : roots) {
                if (root != null && root.isDirectory()) {
                    Log.i(TAG, "Scanning for save files in " + root.getAbsolutePath());
                    collectSaveFiles(root, unique);
                }
            }
        }

        return new ArrayList<>(unique.values());
    }

    private static void collectSaveFiles(File dir, Map<String, File> out)
    {
        File[] children = dir.listFiles();
        if (children == null)
            return;

        for (File child : children) {
            if (child.isDirectory()) {
                // The game's own database lives in Data/ and is not save data.
                if (child.getName().equalsIgnoreCase("Data"))
                    continue;
                collectSaveFiles(child, out);
            } else if (child.isFile() && isSaveFileName(child.getName())) {
                if (!out.containsKey(child.getName()))
                    out.put(child.getName(), child);
            }
        }
    }

    /** Files modified less than this long after the import count as the game's own. */
    private static final long IMPORT_MARGIN_MS = 60_000;

    /**
     * Retrodex: the player's own saves. Everything in the game's save folder,
     * plus save files in the game folder (classic RPG Maker games write there)
     * that were changed after the game was imported or patched. Files that
     * ship inside the game, like "Chap 1 complete.rxdata", are left out.
     * Games copied by hand (no retrodex.json) keep every save file found.
     */
    public static List<File> findUserSaves(File saveDir, File gameDir)
    {
        Map<String, File> unique = new LinkedHashMap<>();
        if (saveDir != null && saveDir.isDirectory())
            collectSaveFiles(saveDir, unique);

        if (gameDir != null && gameDir.isDirectory()) {
            Map<String, File> inGame = new LinkedHashMap<>();
            collectSaveFiles(gameDir, inGame);
            long since = installedAt(gameDir);
            for (File f : inGame.values()) {
                if (since > 0 && f.lastModified() <= since + IMPORT_MARGIN_MS)
                    continue;
                // The same name in both places (saves imported once, then
                // played in a game that writes next to Game.ini): the last
                // one written is the player's.
                File other = unique.get(f.getName());
                if (other == null || f.lastModified() > other.lastModified())
                    unique.put(f.getName(), f);
            }
        }
        return new ArrayList<>(unique.values());
    }

    /** Latest import or patch time from the game's retrodex.json, or 0. */
    private static long installedAt(File gameDir)
    {
        File meta = new File(gameDir, "retrodex.json");
        if (!meta.isFile())
            return 0;
        try (InputStream in = new FileInputStream(meta)) {
            java.io.ByteArrayOutputStream bytes = new java.io.ByteArrayOutputStream();
            copy(in, bytes);
            JSONObject json = new JSONObject(bytes.toString("UTF-8"));
            return Math.max(json.optLong("importedAt", 0), json.optLong("patchedAt", 0));
        } catch (Exception e) {
            Log.w(TAG, "Could not read " + meta, e);
            return 0;
        }
    }

    /**
     * Copies [files] into the document tree selected by the user.
     *
     * @return the names of the files exported.
     */
    public static List<String> exportFiles(Context context, Uri treeUri, List<File> files)
    {
        ContentResolver resolver = context.getContentResolver();
        List<String> exported = new ArrayList<>();
        for (File save : files) {
            try {
                if (copyToTree(resolver, treeUri, save)) {
                    exported.add(save.getName());
                    Log.i(TAG, "Exported " + save.getAbsolutePath());
                }
            } catch (IOException e) {
                Log.w(TAG, "Failed to export " + save.getAbsolutePath(), e);
            }
        }
        return exported;
    }

    /** Copies {@code source} into the folder {@code treeUri} as {@code name}. */
    public static boolean exportAs(Context context, Uri treeUri, File source, String name)
        throws IOException
    {
        ContentResolver resolver = context.getContentResolver();
        Uri document = findOrCreateDocument(resolver, treeUri, name, SAVE_MIME);
        if (document == null)
            return false;
        try (InputStream in = new FileInputStream(source);
             OutputStream out = resolver.openOutputStream(document, "w")) {
            if (out == null)
                return false;
            copy(in, out);
        }
        return true;
    }

    /** The file name shown by the picker for {@code uri}, or null. */
    public static String displayName(Context context, Uri uri)
    {
        try {
            return queryDisplayName(context.getContentResolver(), uri);
        } catch (Exception e) {
            return null;
        }
    }

    /** Names imported and names skipped (not save files, or unreadable). */
    public static final class ImportResult
    {
        public final List<String> imported = new ArrayList<>();
        public final List<String> skipped = new ArrayList<>();
    }

    /**
     * Retrodex: copies the chosen documents into the game's save folder, and
     * also into the game folder when a file with the same name is already
     * there or the game has never saved to its save folder (classic RPG
     * Maker games read their saves from the game folder).
     */
    public static ImportResult importUserSaves(Context context, List<Uri> uris, File saveDir, File gameDir)
    {
        ContentResolver resolver = context.getContentResolver();
        ImportResult result = new ImportResult();
        // Games that never wrote to their save folder keep saves in the game
        // folder (old Essentials, e.g. Opalo, saves to "." when Windows'
        // "Saved Games" folder is not available): put imports there too.
        Map<String, File> existing = new LinkedHashMap<>();
        if (saveDir.isDirectory())
            collectSaveFiles(saveDir, existing);
        boolean gameFolderSaves = existing.isEmpty();
        for (String name : existing.keySet())
            if (gameDir != null && new File(gameDir, name).isFile())
                gameFolderSaves = true;
        saveDir.mkdirs();
        try {
            if (gameDir != null)
                GameSaves.of(context, gameDir).snapshot();
        } catch (IOException e) {
            // No copy of the saves about to be replaced: nothing is replaced.
            Log.w(TAG, "No safety copy, nothing imported", e);
            for (Uri uri : uris)
                result.skipped.add(String.valueOf(displayName(context, uri)));
            return result;
        }
        for (Uri uri : uris) {
            String name = queryDisplayName(resolver, uri);
            if (name == null || name.isEmpty())
                name = new File(String.valueOf(uri.getLastPathSegment())).getName();
            if (!isSaveFileName(name)) {
                Log.w(TAG, "Skipping non-save file: " + name);
                result.skipped.add(name);
                continue;
            }
            try {
                copyFromUri(resolver, uri, new File(saveDir, name));
                File inGame = gameDir == null ? null : new File(gameDir, name);
                if (inGame != null && (inGame.isFile() || gameFolderSaves))
                    copyFromUri(resolver, uri, inGame);
                Log.i(TAG, "Imported " + name + " -> " + saveDir.getAbsolutePath());
                result.imported.add(name);
            } catch (IOException e) {
                Log.w(TAG, "Failed to import save file from " + uri, e);
                result.skipped.add(name);
            }
        }
        return result;
    }

    /**
     * Copies every found save file into the document tree selected by the user.
     *
     * @return the number of save files that were exported.
     */
    public static int exportSaves(Context context, Uri treeUri, File[] roots)
    {
        ContentResolver resolver = context.getContentResolver();
        List<File> saves = findSaveFiles(roots);

        int exported = 0;
        for (File save : saves) {
            try {
                if (copyToTree(resolver, treeUri, save)) {
                    exported++;
                    Log.i(TAG, "Exported " + save.getAbsolutePath());
                }
            } catch (IOException e) {
                Log.w(TAG, "Failed to export " + save.getAbsolutePath(), e);
            }
        }

        return exported;
    }

    /**
     * Copies each selected document into every candidate root, overwriting any
     * existing file with the same name. Non-save files are skipped.
     *
     * @return the number of save files that were imported.
     */
    public static int importSaves(Context context, List<Uri> uris, File[] roots)
    {
        ContentResolver resolver = context.getContentResolver();

        int imported = 0;
        for (Uri uri : uris) {
            try {
                String name = queryDisplayName(resolver, uri);
                if (name == null || name.isEmpty())
                    name = new File(uri.getLastPathSegment()).getName();

                if (!isSaveFileName(name)) {
                    Log.w(TAG, "Skipping non-save file: " + name);
                    continue;
                }

                boolean copied = false;
                if (roots != null) {
                    for (File root : roots) {
                        if (root == null || !root.isDirectory())
                            continue;

                        File dest = new File(root, name);
                        copyFromUri(resolver, uri, dest);
                        Log.i(TAG, "Imported " + name + " -> " + dest.getAbsolutePath());
                        copied = true;
                    }
                }

                if (copied)
                    imported++;
            } catch (IOException e) {
                Log.w(TAG, "Failed to import save file from " + uri, e);
            }
        }

        return imported;
    }

    private static boolean copyToTree(ContentResolver resolver, Uri treeUri, File source)
        throws IOException
    {
        Uri document = findOrCreateDocument(resolver, treeUri, source.getName(), SAVE_MIME);
        if (document == null)
            return false;

        try (InputStream in = new FileInputStream(source);
             OutputStream out = resolver.openOutputStream(document, "w")) {
            if (out == null)
                return false;
            copy(in, out);
        }

        return true;
    }

    private static void copyFromUri(ContentResolver resolver, Uri uri, File dest)
        throws IOException
    {
        java.io.ByteArrayOutputStream data = new java.io.ByteArrayOutputStream();
        try (InputStream in = resolver.openInputStream(uri)) {
            if (in == null)
                throw new IOException("Could not open " + uri);
            copy(in, data);
        }
        if (data.size() == 0)
            throw new IOException("Empty file " + uri);
        // All of it or nothing: a file cut short never replaces a save.
        CloudSaves.write(dest, data.toByteArray());
    }

    /**
     * Returns the document for {@code name} inside {@code treeUri}, reusing an
     * existing one so re-exporting overwrites instead of failing.
     */
    private static Uri findOrCreateDocument(ContentResolver resolver, Uri treeUri,
                                            String name, String mime)
        throws IOException
    {
        String treeDocId = DocumentsContract.getTreeDocumentId(treeUri);

        // Prefer an existing document so we overwrite it rather than fail.
        Uri childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, treeDocId);
        try (Cursor c = resolver.query(childrenUri, new String[] {
                DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME
            }, null, null, null)) {
            if (c != null) {
                while (c.moveToNext()) {
                    if (name.equals(c.getString(1)))
                        return DocumentsContract.buildDocumentUriUsingTree(treeUri, c.getString(0));
                }
            }
        } catch (Exception e) {
            // Some providers don't support listing children; fall through to
            // creating a new document.
        }

        Uri parentUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, treeDocId);
        return DocumentsContract.createDocument(resolver, parentUri, mime, name);
    }

    private static String queryDisplayName(ContentResolver resolver, Uri uri)
    {
        try (Cursor c = resolver.query(uri, new String[] { OpenableColumns.DISPLAY_NAME },
                                       null, null, null)) {
            if (c != null && c.moveToFirst()) {
                int idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME);
                if (idx >= 0)
                    return c.getString(idx);
            }
        }
        return null;
    }

    private static void copy(InputStream in, OutputStream out) throws IOException
    {
        byte[] buffer = new byte[BUFFER_SIZE];
        int n;
        while ((n = in.read(buffer)) > 0)
            out.write(buffer, 0, n);
    }
}
