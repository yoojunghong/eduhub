package com.example.eduhub.web;

import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Path;
import java.time.Duration;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnExpression;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.io.Resource;
import org.springframework.http.CacheControl;
import org.springframework.util.DigestUtils;
import org.springframework.web.servlet.config.annotation.ResourceHandlerRegistry;
import org.springframework.web.servlet.config.annotation.WebMvcConfigurer;

/**
 * jar 밖 화면 폴더(web-root)를 서비스한다. 구조: shell/(셸), mfe/(마이크로프런트엔드). 진입 파일은 항상 새로 확인하고(no-cache), 이름에
 * 해시가 붙은 assets 는 1년 캐시한다. web-root 가 비어 있으면 등록되지 않는다.
 */
@Configuration
@ConditionalOnExpression("!'${eduhub.web-root:}'.isBlank()")
public class FrontendResourceConfig implements WebMvcConfigurer {

  private final String webRoot;

  public FrontendResourceConfig(@Value("${eduhub.web-root}") String webRoot) {
    this.webRoot = webRoot;
  }

  @Override
  public void addResourceHandlers(ResourceHandlerRegistry registry) {
    String shell = location("shell");
    String mfe = location("mfe");
    CacheControl noCache = CacheControl.noCache();
    CacheControl immutable = CacheControl.maxAge(Duration.ofDays(365)).cachePublic().immutable();

    registry
        .addResourceHandler("/index.html", "/*.js")
        .addResourceLocations(shell)
        .setCacheControl(noCache)
        .setUseLastModified(false)
        .setEtagGenerator(FrontendResourceConfig::etag);
    registry
        .addResourceHandler("/assets/**")
        .addResourceLocations(shell + "assets/")
        .setCacheControl(immutable);
    // 허용 앱만 매핑한다 (course.prev 같은 보관 폴더는 매핑되지 않아 공개되지 않는다)
    for (String app : new String[] {"course", "enrollment"}) {
      registry
          .addResourceHandler("/mfe/" + app + "/{entry:remoteEntry[.]js}")
          .addResourceLocations(mfe + app + "/")
          .setCacheControl(noCache)
          .setUseLastModified(false)
          .setEtagGenerator(FrontendResourceConfig::etag);
      registry
          .addResourceHandler("/mfe/" + app + "/assets/**")
          .addResourceLocations(mfe + app + "/assets/")
          .setCacheControl(immutable);
    }
  }

  /** 진입 파일의 ETag. 내용 해시라 롤백·시각 보존 배포로 파일이 바뀌어도 값이 달라져 200이 된다(Last-Modified 304는 끈다). */
  private static String etag(Resource resource) {
    try (InputStream in = resource.getInputStream()) {
      return "\"" + DigestUtils.md5DigestAsHex(in) + "\"";
    } catch (IOException e) {
      return null;
    }
  }

  /** file: 주소(끝 슬래시 포함). 폴더가 아직 없어도 슬래시를 붙여 폴더로 해석되게 한다. */
  private String location(String child) {
    String uri = Path.of(webRoot).resolve(child).toAbsolutePath().normalize().toUri().toString();
    return uri.endsWith("/") ? uri : uri + "/";
  }
}
