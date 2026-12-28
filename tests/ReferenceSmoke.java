import java.awt.Component;
import java.awt.Container;
import java.awt.KeyboardFocusManager;
import java.awt.Point;
import java.awt.Window;
import java.awt.image.BufferedImage;
import java.awt.event.KeyEvent;
import java.awt.event.MouseEvent;
import java.util.concurrent.atomic.AtomicInteger;
import javax.swing.*;

public class ReferenceSmoke {
    static JFrame frame;
    static JButton control;
    static final AtomicInteger actions = new AtomicInteger();

    static boolean hasText(Component component, String value) {
        if (component instanceof JLabel label && value.equals(label.getText())) return true;
        if (component instanceof Container children)
            for (Component child : children.getComponents())
                if (hasText(child, value)) return true;
        return false;
    }

    static boolean tooltipPresent() {
        for (Window window : Window.getWindows())
            if (window.isShowing() && hasText(window, "EN  Batch Reflect")) return true;
        return false;
    }

    static boolean previewPresent() {
        for (Component component : frame.getLayeredPane().getComponents())
            if (component.getClass().getSimpleName().equals("PreviewLayer") && !component.contains(10, 10))
                return true;
        return false;
    }

    static void event(int id) {
        int modifiers = 0;
        KeyboardFocusManager.getCurrentKeyboardFocusManager().dispatchEvent(
            new KeyEvent(control, id, System.currentTimeMillis(), modifiers, KeyEvent.VK_F9, KeyEvent.CHAR_UNDEFINED));
    }

    static void check(boolean value, String message) {
        if (!value) throw new AssertionError(message);
    }

    public static void main(String[] args) throws Exception {
        try {
            SwingUtilities.invokeAndWait(() -> {
                frame = new JFrame("Cubism RU — проверка подсказок");
                control = new JButton("Массовая инверсия ключей");
                control.setActionCommand("unchanged");
                control.addActionListener(event -> {
                    check(event.getActionCommand().equals("unchanged"), "Action command changed");
                    actions.incrementAndGet();
                });
                frame.add(control);
                frame.setSize(450, 260);
                frame.setLocation(50, 100);
                frame.setVisible(true);
                control.requestFocusInWindow();
            });
            Thread.sleep(500);
            SwingUtilities.invokeAndWait(() -> {
                Point screen = control.getLocationOnScreen();
                control.dispatchEvent(new MouseEvent(control, MouseEvent.MOUSE_MOVED,
                    System.currentTimeMillis(), 0, 20, 12, screen.x + 20, screen.y + 12, 0, false, 0));
            });
            Thread.sleep(1300);
            SwingUtilities.invokeAndWait(() -> check(!tooltipPresent(), "Tooltip appeared too early"));
            Thread.sleep(2000);
            SwingUtilities.invokeAndWait(() -> {
                check(tooltipPresent(), "Original tooltip was not shown");
                event(KeyEvent.KEY_PRESSED);
                event(KeyEvent.KEY_RELEASED);
                check(previewPresent(), "F9 did not enable the preview");
                check(!tooltipPresent(), "Toggling did not hide the current tooltip");
                control.doClick(0);
                check(actions.get() == 1, "Button action did not run");
                check(control.getText().equals("Массовая инверсия ключей"), "Preview altered underlying UI text");
                event(KeyEvent.KEY_PRESSED);
                event(KeyEvent.KEY_RELEASED);
                check(!previewPresent(), "F9 did not disable the preview");
                JPopupMenu menu = new JPopupMenu();
                JMenuItem item = menu.add("Выделить объект");
                menu.show(control, 15, 20);
                event(KeyEvent.KEY_PRESSED);
                event(KeyEvent.KEY_RELEASED);
                check(menu.isShowing() && previewPresent(), "Menu closed on F9");
                var pane = frame.getLayeredPane();
                var image = new BufferedImage(pane.getWidth(), pane.getHeight(), BufferedImage.TYPE_INT_ARGB);
                for (Component child : pane.getComponents()) {
                    if (child.getClass().getSimpleName().equals("PreviewLayer")) child.paint(image.createGraphics());
                }
                Point p = SwingUtilities.convertPoint(item, 0, 0, pane);
                int painted = 0;
                for (int x = 0; x < item.getWidth(); x++)
                    if (image.getRGB(p.x+x, p.y+item.getHeight()/2) != 0) painted++;
                check(painted > 10, "Menu caption missing");
                event(KeyEvent.KEY_PRESSED);
                event(KeyEvent.KEY_RELEASED);
                check(menu.isShowing() && !previewPresent(), "Menu closed on return");
                menu.setVisible(false);
                JComboBox<String> box = new JComboBox<>(new String[]{"Выделить объект", "Выделить слой"});
                frame.add(box, java.awt.BorderLayout.NORTH);
                frame.validate();
                box.showPopup();
                for (int i = 0; i < 2; i++) {
                    event(KeyEvent.KEY_PRESSED);
                    event(KeyEvent.KEY_RELEASED);
                    check(box.isPopupVisible() && previewPresent() == (i == 0), "Combo popup failed");
                }
                box.hidePopup();
                System.out.println("Menu overlay and combo popup passed");
            });
            System.out.println("3-second hover, hotkey round trip, click-through and unchanged action passed");
        } finally {
            if (frame != null) SwingUtilities.invokeAndWait(frame::dispose);
        }
    }
}
