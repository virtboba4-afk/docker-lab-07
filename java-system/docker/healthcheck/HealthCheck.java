import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;

/** Проверка состояния без shell и curl: java -cp /hc HealthCheck http://localhost:8080/api */
public class HealthCheck {
    public static void main(String[] args) throws Exception {
        HttpClient client = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(2)).build();
        HttpRequest request = HttpRequest.newBuilder(URI.create(args[0])).timeout(Duration.ofSeconds(3)).build();
        int code = client.send(request, HttpResponse.BodyHandlers.discarding()).statusCode();
        System.exit(code >= 200 && code < 400 ? 0 : 1);
    }
}
