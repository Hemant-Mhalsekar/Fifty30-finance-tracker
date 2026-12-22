package com.financetracker;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import org.junit.jupiter.api.Test;

import com.financetracker.demo.DemoService;

// Without DEMO_EMAIL there is no demo, and nobody is read-only.
class DemoOffIntegrationTest extends AbstractIntegrationTest {

    @Test
    void demoIsNotAvailableWithoutAnAccount() throws Exception {
        mockMvc.perform(post("/api/auth/demo"))
                .andExpect(status().isNotFound())
                .andExpect(jsonPath("$.message").value(DemoService.NOT_AVAILABLE));
        mockMvc.perform(post("/api/auth/app/demo")).andExpect(status().isNotFound());
    }
}
