package com.example.eduhub.web;

import java.io.IOException;
import java.nio.file.Path;
import java.time.Duration;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnExpression;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.io.Resource;
import org.springframework.http.CacheControl;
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
    registry
        .addResourceHandler("/mfe/*/remoteEntry.js")
        .addResourceLocations(mfe)
        .setCacheControl(noCache)
        .setUseLastModified(false)
        .setEtagGenerator(FrontendResourceConfig::etag);
    registry
        .addResourceHandler("/mfe/*/assets/**")
        .addResourceLocations(mfe)
        .setCacheControl(immutable);
  }

  /** 진입 파일의 ETag. 롤백으로 오래된 파일이 돌아와도 값이 달라져 200이 되게 한다(Last-Modified 304는 끈다). */
  private static String etag(Resource resource) {
    try {
      return resource.lastModified() + "-" + resource.contentLength();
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
