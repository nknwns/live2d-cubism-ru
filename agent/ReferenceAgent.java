package cubismru;

import java.awt.AWTEvent;
import java.awt.Color;
import java.awt.Component;
import java.awt.Container;
import java.awt.Dimension;
import java.awt.Graphics;
import java.awt.GraphicsConfiguration;
import java.awt.Insets;
import java.awt.KeyboardFocusManager;
import java.awt.Point;
import java.awt.Rectangle;
import java.awt.Toolkit;
import java.awt.Window;
import java.awt.geom.Area;
import java.awt.event.KeyEvent;
import java.awt.event.MouseEvent;
import java.awt.event.WindowEvent;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;
import java.util.regex.Pattern;
import java.util.zip.ZipFile;
import javax.swing.*;
import javax.swing.table.JTableHeader;

public final class ReferenceAgent {
    private static final int HOVER_DELAY_MS = 3000;
    private static final int PREVIEW_HOVER_DELAY_MS = 100;
    private static final Pattern ENTRY = Pattern.compile("[A-Z0-9]+-\\d+");
    private static final Pattern TEXT_RESOURCE = Pattern.compile(
        "res/i18n/(?:I18N_(?:core3|cubism3)|cubism21/I18N_cn_(?:cubism_proto|lib_[a-z]+))\\.txt");
    private final Map<String, Set<String>> originals;
    private final Timer hover = new Timer(HOVER_DELAY_MS, event -> showOriginal());
    private final Timer previewRefresh = new Timer(180, event -> refreshPreview());
    private final Map<JLayeredPane, PreviewLayer> layers = new HashMap<>();
    private boolean preview;
    private boolean hotkeyDown;
    private Component hoverHost;
    private Point hoverPoint;
    private String hoverOriginal;
    private Popup popup;

    private ReferenceAgent(Map<String, Set<String>> originals) {
        this.originals = originals;
    }

    public static void premain(String unused) {
        String source = System.getProperty("cubismru.original");
        String overlay = System.getProperty("cubismru.overlay");
        if (source == null || overlay == null) return;
        try {
            var agent = new ReferenceAgent(loadOriginals(source, overlay));
            SwingUtilities.invokeLater(agent::start);
        } catch (IOException | RuntimeException error) {
            System.err.println("Cubism RU: English reference unavailable: " + error.getMessage());
        }
    }

    static Map<String, Set<String>> loadOriginals(String source, String overlay) throws IOException {
        Map<String, Set<String>> results = new HashMap<>();
        try (ZipFile sourceZip = new ZipFile(source); ZipFile overlayZip = new ZipFile(overlay)) {
            var entries = overlayZip.entries();
            while (entries.hasMoreElements()) {
                var entry = entries.nextElement();
                if (!TEXT_RESOURCE.matcher(entry.getName()).matches()) continue;
                var sourceEntry = sourceZip.getEntry(entry.getName());
                if (sourceEntry == null) continue;
                List<String> translated;
                List<String> english;
                try (var sourceStream = sourceZip.getInputStream(sourceEntry);
                     var overlayStream = overlayZip.getInputStream(entry)) {
                    english = new String(sourceStream.readAllBytes(), StandardCharsets.UTF_8).lines().toList();
                    translated = new String(overlayStream.readAllBytes(), StandardCharsets.UTF_8).lines().toList();
                }
                if (english.size() != translated.size()) continue;
                for (int i = 0; i < english.size(); i++) {
                    String from = english.get(i);
                    String to = translated.get(i);
                    int separator = from.indexOf('=');
                    if (separator <= 0 || !ENTRY.matcher(from.substring(0, separator)).matches()
                            || !to.startsWith(from.substring(0, separator + 1))) continue;
                    String original = from.substring(separator + 1).strip();
                    String russian = to.substring(separator + 1).strip();
                    if (!caption(original) || !caption(russian)) continue;
                    results.computeIfAbsent(russian, key -> new TreeSet<>(String.CASE_INSENSITIVE_ORDER))
                        .add(original);
                }
            }
        }
        // Untranslated labels do not need a tooltip. Retain ambiguity when a label
        // is both a translation in one context and an existing English label in another.
        results.entrySet().removeIf(entry -> entry.getValue().size() == 1
            && entry.getValue().contains(entry.getKey()));
        return results;
    }

    private static boolean caption(String text) {
        return !text.isBlank() && text.length() <= 160 && text.indexOf('<') < 0
            && !text.contains("\\n") && !text.contains("\\r") && text.indexOf('\t') < 0;
    }

    private void start() {
        hover.setRepeats(false);
        Toolkit.getDefaultToolkit().addAWTEventListener(this::observe,
            AWTEvent.MOUSE_EVENT_MASK | AWTEvent.MOUSE_MOTION_EVENT_MASK | AWTEvent.WINDOW_EVENT_MASK);
        KeyboardFocusManager.getCurrentKeyboardFocusManager().addKeyEventDispatcher(this::hotkey);
    }

    private boolean hotkey(KeyEvent event) {
        if (event.getKeyCode() != KeyEvent.VK_F9) return false;
        if (event.getID() == KeyEvent.KEY_RELEASED && hotkeyDown) {
            hotkeyDown = false;
            return true;
        }
        if (event.getID() != KeyEvent.KEY_PRESSED || event.getModifiersEx() != 0) return false;
        if (!hotkeyDown) {
            hotkeyDown = true;
            resetHover();
            preview = !preview;
            if (preview) {
                refreshPreview();
                previewRefresh.start();
            } else {
                previewRefresh.stop();
                layers.forEach((pane, layer) -> {
                    pane.remove(layer);
                    pane.repaint();
                });
                layers.clear();
            }
        }
        return true;
    }

    private void observe(AWTEvent event) {
        if (event instanceof WindowEvent windowEvent) {
            if (windowEvent.getID() == WindowEvent.WINDOW_DEACTIVATED
                    || windowEvent.getID() == WindowEvent.WINDOW_ICONIFIED
                    || windowEvent.getID() == WindowEvent.WINDOW_CLOSED) {
                hotkeyDown = false;
                resetHover();
            }
            return;
        }
        if (!(event instanceof MouseEvent mouse)) return;
        if (mouse.getID() != MouseEvent.MOUSE_MOVED && mouse.getID() != MouseEvent.MOUSE_ENTERED) {
            if (mouse.getID() == MouseEvent.MOUSE_EXITED || mouse.getID() == MouseEvent.MOUSE_PRESSED
                    || mouse.getID() == MouseEvent.MOUSE_DRAGGED) resetHover();
            return;
        }
        Component host = mouse.getComponent();
        if (host == null || !host.isShowing()) return;
        Point local = mouse.getPoint();
        if (host instanceof Container container) {
            Component deepest = SwingUtilities.getDeepestComponentAt(container, local.x, local.y);
            if (deepest != null && deepest != host) {
                local = SwingUtilities.convertPoint(host, local, deepest);
                host = deepest;
            }
        }
        String text = textAt(host, local);
        Set<String> choices = choices(text);
        if (choices.isEmpty() && host instanceof JComponent component) {
            choices = choices(component.getToolTipText());
        }
        if (choices.isEmpty()) {
            resetHover();
            return;
        }
        String original = String.join("  /  ", choices);
        Point point = mouse.getLocationOnScreen();
        if (host == hoverHost && original.equals(hoverOriginal) && point.distanceSq(hoverPoint) <= 16) return;
        resetHover();
        hoverHost = host;
        hoverPoint = point;
        hoverOriginal = original;
        hover.setInitialDelay(preview ? PREVIEW_HOVER_DELAY_MS : HOVER_DELAY_MS);
        hover.restart();
    }

    private Set<String> choices(String text) {
        return text == null ? Set.of() : originals.getOrDefault(text.strip(), Set.of());
    }

    private static String textAt(Component component, Point point) {
        if (component instanceof JTableHeader header) {
            int column = header.columnAtPoint(point);
            return column < 0 ? null : asText(header.getColumnModel().getColumn(column).getHeaderValue());
        }
        if (component instanceof JTabbedPane tabs) {
            int tab = tabs.indexAtLocation(point.x, point.y);
            return tab < 0 ? null : tabs.getTitleAt(tab);
        }
        if (component instanceof JList<?> list && list.getParent() instanceof JViewport
                && SwingUtilities.getAncestorOfClass(JPopupMenu.class, list) != null) {
            int item = list.locationToIndex(point);
            return item >= 0 && list.getCellBounds(item, item).contains(point)
                ? asText(list.getModel().getElementAt(item)) : null;
        }
        return captionOf(component);
    }

    private static String captionOf(Component component) {
        if (component instanceof JLabel label) return label.getText();
        if (component instanceof AbstractButton button) return button.getText();
        if (component instanceof JComboBox<?> combo && !combo.isEditable()) return asText(combo.getSelectedItem());
        return null;
    }

    private static String asText(Object value) {
        return value instanceof String text ? text : null;
    }

    private void resetHover() {
        hover.stop();
        if (popup != null) popup.hide();
        popup = null;
        hoverHost = null;
        hoverOriginal = null;
    }

    private void showOriginal() {
        if (hoverHost == null || !hoverHost.isShowing()) return;
        JLabel label = new JLabel("EN  " + hoverOriginal);
        label.setOpaque(true);
        label.setBackground(theme("ToolTip.background", new Color(255, 247, 215)));
        label.setForeground(theme("ToolTip.foreground", Color.BLACK));
        label.setBorder(BorderFactory.createCompoundBorder(
            BorderFactory.createLineBorder(theme("ToolTip.foreground", Color.GRAY)),
            BorderFactory.createEmptyBorder(4, 7, 4, 7)));
        Rectangle bounds = usableScreen(hoverHost.getGraphicsConfiguration());
        Dimension size = label.getPreferredSize();
        int x = Math.max(bounds.x, Math.min(hoverPoint.x + 14, bounds.x + bounds.width - size.width));
        int y = hoverPoint.y + 26;
        if (y + size.height > bounds.y + bounds.height) y = hoverPoint.y - size.height - 8;
        popup = PopupFactory.getSharedInstance().getPopup(hoverHost, label, x, y);
        popup.show();
    }

    private static Rectangle usableScreen(GraphicsConfiguration configuration) {
        Rectangle area = configuration.getBounds();
        Insets edge = Toolkit.getDefaultToolkit().getScreenInsets(configuration);
        return new Rectangle(area.x + edge.left, area.y + edge.top,
            area.width - edge.left - edge.right, area.height - edge.top - edge.bottom);
    }

    private static Color theme(String key, Color fallback) {
        Color color = UIManager.getColor(key);
        return color == null ? fallback : color;
    }

    private void refreshPreview() {
        Set<JLayeredPane> visible = new HashSet<>();
        for (Window window : Window.getWindows()) {
            if (window.isShowing() && (window instanceof JFrame || window instanceof JDialog
                    || window instanceof JWindow && window.getType() == Window.Type.POPUP)
                    && window instanceof RootPaneContainer root) {
                JLayeredPane pane = root.getLayeredPane();
                visible.add(pane);
                PreviewLayer layer = layers.computeIfAbsent(pane, key -> {
                    var created = new PreviewLayer(root.getRootPane());
                    key.add(created, JLayeredPane.DRAG_LAYER);
                    return created;
                });
                layer.setBounds(0, 0, pane.getWidth(), pane.getHeight());
                layer.repaint();
            }
        }
        layers.entrySet().removeIf(entry -> {
            if (visible.contains(entry.getKey())) return false;
            entry.getKey().remove(entry.getValue());
            return true;
        });
    }

    private final class PreviewLayer extends JComponent {
        private final JRootPane root;

        PreviewLayer(JRootPane root) {
            this.root = root;
            setOpaque(false);
            setFocusable(false);
        }

        @Override public boolean contains(int x, int y) {
            return false; // The preview never receives clicks.
        }

        @Override protected void paintComponent(Graphics graphics) {
            // Paint frontmost popups first, masking their bounds from lower captions.
            for (Component child : root.getLayeredPane().getComponentsInLayer(JLayeredPane.POPUP_LAYER)) {
                if (!child.isShowing()) continue;
                drawTree(child, graphics);
                Area remaining = new Area(graphics.getClip() != null ? graphics.getClip() : getVisibleRect());
                remaining.subtract(new Area(child.getBounds()));
                graphics.setClip(remaining);
            }
            if (root.getJMenuBar() != null) drawTree(root.getJMenuBar(), graphics);
            drawTree(root.getContentPane(), graphics);
        }

        private void drawTree(Component component, Graphics graphics) {
            if (!component.isShowing()) return;
            if (component instanceof JList<?> list
                    && SwingUtilities.getAncestorOfClass(JPopupMenu.class, list) != null) {
                int last = list.getLastVisibleIndex();
                for (int i = list.getFirstVisibleIndex(); i >= 0 && i <= last; i++)
                    drawCaption(list, list.getCellBounds(i, i), asText(list.getModel().getElementAt(i)), graphics);
                return;
            }
            if (component instanceof JTabbedPane tabs) {
                for (int i = 0; i < tabs.getTabCount(); i++)
                    drawCaption(tabs, tabs.getBoundsAt(i), tabs.getTitleAt(i), graphics);
            } else if (component instanceof JTableHeader header) {
                for (int i = 0; i < header.getColumnModel().getColumnCount(); i++)
                    drawCaption(header, header.getHeaderRect(i),
                        asText(header.getColumnModel().getColumn(i).getHeaderValue()), graphics);
            } else if (component instanceof JComponent swing) {
                String title = captionOf(swing);
                if (title != null && !title.isBlank()) drawCaption(swing, textBounds(swing), title, graphics);
            }
            if (component instanceof Container children && !(component instanceof JTable)
                    && !(component instanceof JComboBox<?>)) {
                for (Component child : children.getComponents()) drawTree(child, graphics);
            }
        }

        private Rectangle textBounds(JComponent component) {
            if (component instanceof JLabel label) {
                return alignedText(label, label.getText(), label.getIcon(), label.getIconTextGap(),
                    label.getVerticalAlignment(), label.getHorizontalAlignment(),
                    label.getVerticalTextPosition(), label.getHorizontalTextPosition());
            }
            if (component instanceof AbstractButton button) {
                return alignedText(button, button.getText(), button.getIcon(), button.getIconTextGap(),
                    button.getVerticalAlignment(), button.getHorizontalAlignment(),
                    button.getVerticalTextPosition(), button.getHorizontalTextPosition());
            }
            return component.getVisibleRect();
        }

        private Rectangle alignedText(JComponent widget, String text, Icon icon, int gap,
                int vAlign, int hAlign, int vPosition, int hPosition) {
            Insets insets = widget.getInsets();
            Rectangle view = new Rectangle(insets.left, insets.top,
                widget.getWidth() - insets.left - insets.right, widget.getHeight() - insets.top - insets.bottom);
            Rectangle label = new Rectangle();
            SwingUtilities.layoutCompoundLabel(widget, widget.getFontMetrics(widget.getFont()), text, icon,
                vAlign, hAlign, vPosition, hPosition, view, new Rectangle(), label, gap);
            // Allow a longer English caption to use spare space inside the same control.
            label.width = Math.max(label.width, view.x + view.width - label.x);
            return label;
        }

        private void drawCaption(JComponent widget, Rectangle box, String text, Graphics graphics) {
            Set<String> choices = choices(text);
            if (choices.size() != 1 || box == null) return;
            String english = choices.iterator().next();
            Rectangle visible = box.intersection(widget.getVisibleRect());
            if (visible.isEmpty()) return;
            Rectangle area = SwingUtilities.convertRectangle(widget, visible, this);
            var font = widget.getFont();
            var metrics = getFontMetrics(font);
            if (area.height < metrics.getAscent() || area.width < 8) return;
            Graphics copy = graphics.create(area.x, area.y, area.width, area.height);
            try {
                copy.setFont(font);
                copy.setColor(theme("ToolTip.background", new Color(255, 247, 215)));
                copy.fillRect(0, 0, area.width, area.height);
                copy.setColor(theme("ToolTip.foreground", Color.BLACK));
                String fitted = clipped(english, metrics, area.width - 3);
                copy.drawString(fitted, 1, (area.height - metrics.getHeight()) / 2 + metrics.getAscent());
            } finally {
                copy.dispose();
            }
        }

        private String clipped(String text, java.awt.FontMetrics metrics, int width) {
            if (metrics.stringWidth(text) <= width) return text;
            int end = text.length();
            while (end > 0 && metrics.stringWidth(text.substring(0, end) + "…") > width) end--;
            return text.substring(0, end) + "…";
        }
    }
}
