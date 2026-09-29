package arena.fx;

import javax.swing.JOptionPane;
import javax.swing.SwingUtilities;
import java.awt.GraphicsEnvironment;
import java.io.PrintWriter;
import java.io.StringWriter;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.nio.file.StandardOpenOption;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.util.concurrent.atomic.AtomicBoolean;

/** Records fatal startup failures before JavaFX is available and tells the user where to find the log. */
final class StartupDiagnostics {

    private static final DateTimeFormatter FILE_TIME = DateTimeFormatter.ofPattern("yyyyMMdd-HHmmss-SSS");
    private static final DateTimeFormatter DISPLAY_TIME = DateTimeFormatter.ISO_LOCAL_DATE_TIME;
    private static final AtomicBoolean FAILURE_REPORTED = new AtomicBoolean();
    private static final AtomicBoolean STARTUP_COMPLETE = new AtomicBoolean();

    private StartupDiagnostics() { }

    static void installDefaultHandler() {
        Thread.setDefaultUncaughtExceptionHandler((thread, failure) -> {
            System.err.println("Uncaught exception on thread " + thread.getName());
            failure.printStackTrace(System.err);
            reportFatal(failure);
        });
    }

    static void reportFatal(Throwable failure) {
        if (!FAILURE_REPORTED.compareAndSet(false, true)) return;

        Path logPath = writeLog(failure);
        String message = (STARTUP_COMPLETE.get()
                ? "The Unbroken encountered a serious problem."
                : "The Unbroken could not start.") + "\n\n"
                + (logPath == null
                ? "A diagnostic log could not be created. Please contact the person who provided the game."
                : "A diagnostic log has been saved to:\n" + logPath.toAbsolutePath());
        String title = STARTUP_COMPLETE.get()
                ? "The Unbroken encountered an error"
                : "The Unbroken could not start";
        showMessage(title, message);
    }

    private static Path writeLog(Throwable failure) {
        LocalDateTime now = LocalDateTime.now();
        String localAppData = System.getenv("LOCALAPPDATA");
        Path base = localAppData == null || localAppData.trim().isEmpty()
                ? Paths.get(System.getProperty("user.home", "."), ".the-unbroken-gladiators-rise")
                : Paths.get(localAppData, "TheUnbrokenGladiatorsRise");
        Path log = base.resolve("logs").resolve("startup-error-" + FILE_TIME.format(now) + ".log");

        StringWriter stack = new StringWriter();
        failure.printStackTrace(new PrintWriter(stack));
        String content = "The Unbroken: Gladiator's Rise startup failure\n"
                + "Timestamp: " + DISPLAY_TIME.format(now) + "\n"
                + "Java version: " + property("java.version") + "\n"
                + "Java runtime: " + property("java.runtime.version") + "\n"
                + "Java vendor: " + property("java.vendor") + "\n"
                + "OS name: " + property("os.name") + "\n"
                + "OS version: " + property("os.version") + "\n"
                + "OS architecture: " + property("os.arch") + "\n"
                + "Exception type: " + failure.getClass().getName() + "\n"
                + "Exception message: " + String.valueOf(failure.getMessage()) + "\n\n"
                + "Stack trace:\n" + stack;
        try {
            Files.createDirectories(log.getParent());
            Files.write(log, content.getBytes(StandardCharsets.UTF_8),
                    StandardOpenOption.CREATE_NEW, StandardOpenOption.WRITE);
            return log;
        } catch (Exception loggingFailure) {
            System.err.println("Could not write startup diagnostic log to " + log.toAbsolutePath());
            loggingFailure.printStackTrace(System.err);
            return null;
        }
    }

    private static String property(String name) {
        try {
            return System.getProperty(name, "unavailable");
        } catch (SecurityException exception) {
            return "unavailable";
        }
    }

    private static void showMessage(String title, String message) {
        try {
            if (GraphicsEnvironment.isHeadless()) {
                System.err.println(message);
                return;
            }
            Runnable showDialog = () -> JOptionPane.showMessageDialog(null, message,
                    title, JOptionPane.ERROR_MESSAGE);
            if (SwingUtilities.isEventDispatchThread()) {
                showDialog.run();
            } else {
                SwingUtilities.invokeAndWait(showDialog);
            }
        } catch (Throwable displayFailure) {
            System.err.println(message);
            displayFailure.printStackTrace(System.err);
        }
    }

    static void markStartupComplete() {
        STARTUP_COMPLETE.set(true);
    }
}
