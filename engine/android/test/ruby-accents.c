/* Starts Ruby as mkxp-z does (binding-mri.cpp: same calls, same thread stack as
 * on Android, the game's folder as the only load path) from the folder given,
 * then does what games do there. Exit status 0 when everything worked.
 * Used by .github/workflows/ruby-accents-check.yml. */
#include <pthread.h>
#include <ruby.h>
#include <ruby/encoding.h>
#include <stdio.h>
#include <unistd.h>

static int failed = 1;

static const char *GAME =
    "# encoding: utf-8\n"
    "def check(what, ok)\n"
    "  $stderr.puts \"#{ok ? 'ok  ' : 'FAIL'} #{what}\"\n"
    "  $bad = true unless ok\n"
    "end\n"
    "check 'file names are UTF-8', Encoding.find('filesystem') == Encoding::UTF_8\n"
    "dir = Dir.pwd\n"
    "check 'Dir.pwd', dir.encoding == Encoding::UTF_8 && dir.valid_encoding?\n"
    "File.write('Città é.txt', 'ciao')\n"
    "File.write('mòdulo.rb', '$loaded = true')\n"
    "check 'Dir.glob', Dir.glob('*.txt') == ['Città é.txt']\n"
    "check 'whole path', File.read(File.join(dir, 'Città é.txt')) == 'ciao'\n"
    "check 'relative path', File.exist?('Città é.txt')\n"
    "check 'path in bytes', File.read('Città é.txt'.b) == 'ciao'\n"
    "require './mòdulo'\n"
    "check 'require of a file with an accent', $loaded\n"
    "$: << File.join(dir, 'lìb')\n"
    "missing = begin; require 'not-there'; rescue LoadError; true; end\n"
    "check 'require of a missing file', missing == true\n"
    "check 'text conversion', 'é'.encode('ISO-8859-1').bytes == [233]\n"
    "raise 'something failed' if $bad\n";

static int run(const char *what, const char *code) {
    int state;
    rb_eval_string_protect(code, &state);
    if (!state)
        return 1;
    VALUE e = rb_errinfo();
    rb_set_errinfo(Qnil);
    VALUE text = rb_obj_as_string(e);
    fprintf(stderr, "FAIL %s: %s: %s\n", what, rb_obj_classname(e), StringValueCStr(text));
    return 0;
}

static void *game(void *unused) {
    int argc = 0, state;
    char **argv = 0, cwd[4096];
    char *args[] = {"mkxp-z", "-e "};
    ruby_sysinit(&argc, &argv);
    RUBY_INIT_STACK;
    ruby_init();
    void *node = ruby_options(2, args);
    if (ruby_executable_node(node, &state))
        state = ruby_exec_node(node);
    if (state)
        return 0;
    rb_enc_set_default_internal(rb_enc_from_encoding(rb_utf8_encoding()));
    rb_enc_set_default_external(rb_enc_from_encoding(rb_utf8_encoding()));
    VALUE paths = rb_gv_get(":");
    rb_ary_clear(paths);
    if (!getcwd(cwd, sizeof cwd))
        return 0;
    rb_ary_push(paths, rb_utf8_str_new_cstr(cwd));
    if (run("require 'zlib'", "require('zlib')") && run("game", GAME))
        failed = 0;
    return 0;
}

int main(int argc, char **argv) {
    pthread_t thread;
    pthread_attr_t attr;
    if (argc < 2 || chdir(argv[1])) {
        perror("folder");
        return 2;
    }
    pthread_attr_init(&attr);
    pthread_attr_setstacksize(&attr, 1040384); /* Android's default */
    pthread_create(&thread, &attr, game, 0);
    pthread_join(thread, 0);
    return failed;
}
