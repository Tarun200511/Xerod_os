#include <gtk/gtk.h>
#include <gtk-layer-shell.h>
#include <stdlib.h>

static void on_clicked(GtkButton *button, gpointer user_data) {
    (void)button;
    (void)user_data;
    g_spawn_command_line_async("/usr/local/bin/xerod-kbd-toggle", NULL);
}

int main(int argc, char **argv) {
    gtk_init(&argc, &argv);

    GtkWidget *window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
    gtk_window_set_decorated(GTK_WINDOW(window), FALSE);
    gtk_window_set_resizable(GTK_WINDOW(window), FALSE);

    gtk_layer_init_for_window(GTK_WINDOW(window));
    gtk_layer_set_layer(GTK_WINDOW(window), GTK_LAYER_SHELL_LAYER_OVERLAY);
    gtk_layer_set_keyboard_mode(GTK_WINDOW(window), GTK_LAYER_SHELL_KEYBOARD_MODE_NONE);
    gtk_layer_set_anchor(GTK_WINDOW(window), GTK_LAYER_SHELL_EDGE_BOTTOM, TRUE);
    gtk_layer_set_anchor(GTK_WINDOW(window), GTK_LAYER_SHELL_EDGE_RIGHT, TRUE);
    gtk_layer_set_margin(GTK_WINDOW(window), GTK_LAYER_SHELL_EDGE_BOTTOM, 14);
    gtk_layer_set_margin(GTK_WINDOW(window), GTK_LAYER_SHELL_EDGE_RIGHT, 14);

    GtkWidget *btn = gtk_button_new_with_label("⌨");
    gtk_widget_set_size_request(btn, 48, 40);
    g_signal_connect(btn, "clicked", G_CALLBACK(on_clicked), NULL);

    GtkCssProvider *css = gtk_css_provider_new();
    gtk_css_provider_load_from_data(css,
        "window { background: transparent; }\n"
        "button { background: rgba(19, 26, 38, 0.82); color: #e6edf3; "
        "border: 1px solid rgba(148, 163, 184, 0.4); border-radius: 999px; "
        "font-size: 16px; padding: 4px 10px; }\n",
        -1, NULL);
    gtk_style_context_add_provider_for_screen(
        gdk_screen_get_default(),
        GTK_STYLE_PROVIDER(css),
        GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);

    gtk_container_add(GTK_CONTAINER(window), btn);
    gtk_widget_show_all(window);
    gtk_main();
    return 0;
}
