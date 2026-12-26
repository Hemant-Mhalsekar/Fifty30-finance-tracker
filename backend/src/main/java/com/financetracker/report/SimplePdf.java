package com.financetracker.report;

import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/**
 * A tiny PDF writer for the monthly report: A4 pages with text in the built-in Helvetica fonts,
 * filled rectangles and lines. No library, no fonts to embed. Helvetica has no ₹, so amounts are
 * written "Rs 1,234". Coordinates are points from the top-left corner (PDF's own start at the
 * bottom-left; this class flips them).
 */
final class SimplePdf {

    static final float WIDTH = 595.28f;
    static final float HEIGHT = 841.89f;

    private final List<StringBuilder> pages = new ArrayList<>();
    private StringBuilder page;

    SimplePdf() {
        newPage();
    }

    void newPage() {
        page = new StringBuilder();
        pages.add(page);
    }

    /** Text with its baseline at y. */
    void text(float x, float y, float size, boolean bold, String text, float[] rgb) {
        page.append(String.format(Locale.ROOT, "BT %s rg /%s %.1f Tf %.2f %.2f Td (%s) Tj ET%n",
                color(rgb), bold ? "F2" : "F1", size, x, HEIGHT - y, escape(text)));
    }

    /** Text ending at x (for amounts in a column). */
    void textRight(float x, float y, float size, boolean bold, String text, float[] rgb) {
        text(x - width(text, size, bold), y, size, bold, text, rgb);
    }

    void rect(float x, float y, float w, float h, float[] rgb) {
        page.append(String.format(Locale.ROOT, "%s rg %.2f %.2f %.2f %.2f re f%n", color(rgb), x, HEIGHT - y - h, w, h));
    }

    void line(float x1, float y1, float x2, float y2, float[] rgb) {
        page.append(String.format(Locale.ROOT, "%s RG 0.6 w %.2f %.2f m %.2f %.2f l S%n",
                color(rgb), x1, HEIGHT - y1, x2, HEIGHT - y2));
    }

    /** Roughly how wide text is in Helvetica, for right-aligning and cutting long names. */
    static float width(String text, float size, boolean bold) {
        float units = 0;
        for (char c : text.toCharArray()) {
            if (c == ' ' || c == '.' || c == ',' || c == 'i' || c == 'l' || c == 'j' || c == '\'' || c == '|') {
                units += 0.28f;
            } else if (c == 'm' || c == 'w' || c == 'M' || c == 'W') {
                units += 0.83f;
            } else if (Character.isUpperCase(c) || Character.isDigit(c)) {
                units += bold ? 0.67f : 0.62f;
            } else {
                units += bold ? 0.58f : 0.53f;
            }
        }
        return units * size;
    }

    /** Cut to fit a width, with an ellipsis. */
    static String fit(String text, float size, boolean bold, float max) {
        if (width(text, size, bold) <= max) {
            return text;
        }
        String cut = text;
        while (!cut.isEmpty() && width(cut + "...", size, bold) > max) {
            cut = cut.substring(0, cut.length() - 1);
        }
        return cut.strip() + "...";
    }

    byte[] bytes() {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        List<Integer> offsets = new ArrayList<>();
        StringBuilder head = new StringBuilder("%PDF-1.4\n");
        write(out, head.toString());
        // 1 catalog, 2 pages, 3 Helvetica, 4 Helvetica-Bold, then a page and its content for each page.
        int count = pages.size();
        StringBuilder kids = new StringBuilder();
        for (int i = 0; i < count; i++) {
            kids.append(5 + i * 2).append(" 0 R ");
        }
        List<String> objects = new ArrayList<>();
        objects.add("<< /Type /Catalog /Pages 2 0 R >>");
        objects.add("<< /Type /Pages /Kids [" + kids.toString().strip() + "] /Count " + count + " >>");
        objects.add("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>");
        objects.add("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>");
        for (int i = 0; i < count; i++) {
            objects.add(String.format(Locale.ROOT,
                    "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %.2f %.2f] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents %d 0 R >>",
                    WIDTH, HEIGHT, 6 + i * 2));
            byte[] content = pages.get(i).toString().getBytes(StandardCharsets.ISO_8859_1);
            objects.add("<< /Length " + content.length + " >>\nstream\n" + pages.get(i) + "endstream");
        }
        for (int i = 0; i < objects.size(); i++) {
            offsets.add(out.size());
            write(out, (i + 1) + " 0 obj\n" + objects.get(i) + "\nendobj\n");
        }
        int xref = out.size();
        StringBuilder tail = new StringBuilder("xref\n0 " + (objects.size() + 1) + "\n0000000000 65535 f \n");
        for (int offset : offsets) {
            tail.append(String.format(Locale.ROOT, "%010d 00000 n \n", offset));
        }
        tail.append("trailer\n<< /Size ").append(objects.size() + 1).append(" /Root 1 0 R >>\nstartxref\n")
                .append(xref).append("\n%%EOF\n");
        write(out, tail.toString());
        return out.toByteArray();
    }

    private static void write(ByteArrayOutputStream out, String s) {
        out.writeBytes(s.getBytes(StandardCharsets.ISO_8859_1));
    }

    private static String color(float[] rgb) {
        return String.format(Locale.ROOT, "%.3f %.3f %.3f", rgb[0], rgb[1], rgb[2]);
    }

    // Helvetica (WinAnsi) covers Latin-1: anything else becomes "?", and ₹ becomes "Rs".
    private static String escape(String text) {
        StringBuilder out = new StringBuilder();
        for (char c : text.replace("₹", "Rs ").replace("–", "-").replace("—", "-").replace("’", "'")
                .replace("·", "|").toCharArray()) {
            if (c == '(' || c == ')' || c == '\\') {
                out.append('\\').append(c);
            } else if (c >= 32 && c <= 255) {
                out.append(c);
            } else {
                out.append('?');
            }
        }
        return out.toString();
    }
}
