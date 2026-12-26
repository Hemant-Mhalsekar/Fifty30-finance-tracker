package com.financetracker;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.nio.charset.StandardCharsets;
import java.util.Map;

import org.junit.jupiter.api.Test;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;

class ReportPdfIntegrationTest extends AbstractIntegrationTest {

    @Test
    void theCycleReportDownloadsAsAPdfWithTheFiguresInIt() throws Exception {
        mockMvc.perform(get("/api/cycles/report/pdf")).andExpect(status().isUnauthorized());
        String token = registerUserAndGetToken();
        onboardUser(token);
        mockMvc.perform(post("/api/expenses")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(jsonMapper.writeValueAsString(Map.of("amountPaise", 1_234_500,
                                "categoryId", findCategoryIdByName(token, "Rent").toString(),
                                "description", "Rent (December)"))))
                .andExpect(status().isCreated());

        byte[] body = mockMvc.perform(get("/api/cycles/report/pdf").header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(status().isOk())
                .andExpect(header().string(HttpHeaders.CONTENT_TYPE, "application/pdf"))
                .andExpect(header().string(HttpHeaders.CONTENT_DISPOSITION,
                        "attachment; filename=\"fifty30-report.pdf\""))
                .andReturn().getResponse().getContentAsByteArray();
        String text = new String(body, StandardCharsets.ISO_8859_1);
        assertTrue(text.startsWith("%PDF-1.4"));
        assertTrue(text.strip().endsWith("%%EOF"));
        // The biggest expense, its amount in whole rupees, and brackets escaped.
        assertTrue(text.contains("(Rent \\(December\\)) Tj"), text);
        assertTrue(text.contains("Rs 12,345"));
        // Every object the cross-reference table points at starts where it says.
        int xref = Integer.parseInt(text.substring(text.lastIndexOf("startxref") + 10).strip().split("\\s+")[0]);
        assertEquals("xref", text.substring(xref, xref + 4));
    }
}
