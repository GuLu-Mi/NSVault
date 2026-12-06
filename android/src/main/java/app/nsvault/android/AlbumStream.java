package app.nsvault.android;

import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FilterInputStream;
import java.io.IOException;
import java.util.HashMap;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.json.JSONObject;

final class AlbumStream {
    private static final Pattern PATH = Pattern.compile("/album-media/([a-f0-9]{64})/([a-f0-9]{64})");
    private static final Pattern RANGE = Pattern.compile("bytes=(\\d*)-(\\d*)");

    static WebResourceResponse open(WebResourceRequest request, LocalSync sync, File mediaDirectory) {
        String method = request.getMethod();
        Matcher path = PATH.matcher(request.getUrl().getPath());
        if ((!method.equals("GET") && !method.equals("HEAD")) || !path.matches()) return missing();
        Map<String, String> headers = request.getRequestHeaders();
        if ("cross-site".equals(header(headers, "Sec-Fetch-Site")) ||
            "same-site".equals(header(headers, "Sec-Fetch-Site"))) return missing();
        try {
            JSONObject reply = sync.albumFile(path.group(1), path.group(2));
            JSONObject item = reply.getJSONObject("Item");
            File file = new File(mediaDirectory, path.group(2)).getCanonicalFile();
            long length = item.getLong("Size");
            String mime = item.getString("Mime");
            if (!file.getParentFile().equals(mediaDirectory.getCanonicalFile()) || !file.isFile() ||
                length <= 0 || file.length() != length ||
                !(mime.startsWith("image/") || mime.startsWith("video/"))) return missing();

            Map<String, String> response = new HashMap<>();
            response.put("Accept-Ranges", "bytes");
            response.put("Cache-Control", "no-store");
            response.put("X-Content-Type-Options", "nosniff");
            String range = header(headers, "Range");
            long start = 0, end = length - 1;
            if (!range.isEmpty()) {
                Matcher match = RANGE.matcher(range);
                if (!match.matches() || match.group(1).isEmpty() && match.group(2).isEmpty()) return invalid(length);
                try {
                    if (match.group(1).isEmpty()) {
                        long tail = Long.parseLong(match.group(2));
                        start = Math.max(0, length - tail);
                    } else {
                        start = Long.parseLong(match.group(1));
                        if (!match.group(2).isEmpty()) end = Math.min(end, Long.parseLong(match.group(2)));
                    }
                } catch (NumberFormatException invalidRange) {
                    return invalid(length);
                }
                if (start > end) return invalid(length);
                response.put("Content-Range", "bytes " + start + "-" + end + "/" + length);
            }
            long count = end - start + 1;
            response.put("Content-Length", Long.toString(count));
            boolean partial = !range.isEmpty();
            return new WebResourceResponse(mime, null, partial ? 206 : 200, partial ? "Partial Content" : "OK",
                response, method.equals("HEAD") ? empty() : new Segment(file, start, count));
        } catch (Exception error) {
            return missing();
        }
    }

    private static String header(Map<String, String> headers, String name) {
        for (Map.Entry<String, String> field : headers.entrySet()) {
            if (field.getKey().equalsIgnoreCase(name)) return field.getValue();
        }
        return "";
    }

    private static WebResourceResponse invalid(long length) {
        return new WebResourceResponse("text/plain", "UTF-8", 416, "Range Not Satisfiable",
            java.util.Collections.singletonMap("Content-Range", "bytes */" + length), empty());
    }

    private static WebResourceResponse missing() {
        return new WebResourceResponse("text/plain", "UTF-8", 404, "Not Found", null, empty());
    }

    private static ByteArrayInputStream empty() { return new ByteArrayInputStream(new byte[0]); }

    private static final class Segment extends FilterInputStream {
        private long remaining;

        Segment(File file, long start, long count) throws IOException {
            super(new FileInputStream(file));
            try {
                ((FileInputStream) in).getChannel().position(start);
            } catch (IOException error) {
                in.close();
                throw error;
            }
            remaining = count;
        }

        @Override public int read() throws IOException {
            if (remaining == 0) return -1;
            int byteRead = in.read();
            if (byteRead >= 0) remaining--;
            return byteRead;
        }

        @Override public int read(byte[] buffer, int offset, int count) throws IOException {
            if (count == 0) return 0;
            if (remaining == 0) return -1;
            int read = in.read(buffer, offset, (int) Math.min(remaining, count));
            if (read > 0) remaining -= read;
            return read;
        }

        @Override public long skip(long bytes) throws IOException {
            long skipped = in.skip(Math.max(0, Math.min(remaining, bytes)));
            remaining -= skipped;
            return skipped;
        }

        @Override public int available() throws IOException {
            return (int) Math.min(remaining, in.available());
        }
    }
}
