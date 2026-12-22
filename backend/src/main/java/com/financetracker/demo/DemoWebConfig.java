package com.financetracker.demo;

import org.springframework.context.annotation.Configuration;
import org.springframework.web.servlet.config.annotation.InterceptorRegistry;
import org.springframework.web.servlet.config.annotation.WebMvcConfigurer;

@Configuration
public class DemoWebConfig implements WebMvcConfigurer {

    private final DemoReadOnlyInterceptor readOnly;

    public DemoWebConfig(DemoReadOnlyInterceptor readOnly) {
        this.readOnly = readOnly;
    }

    @Override
    public void addInterceptors(InterceptorRegistry registry) {
        registry.addInterceptor(readOnly).addPathPatterns("/api/**");
    }
}
