package com.financetracker;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.UUID;

import org.hamcrest.Matchers;
import org.junit.jupiter.api.Test;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.ResultActions;

import com.financetracker.smartadd.SmartAddService;

// Smart add without AI (no key in tests): patterns, the user's history and known merchants.
class SmartAddIntegrationTest extends AbstractIntegrationTest {

    @Test
    void readsMessagesAndLinesAndGuessesCategoriesWithoutSavingAnything() throws Exception {
        String token = registerUserAndGetToken();
        onboardUser(token);
        UUID utilities = findCategoryIdByName(token, "Utilities and Bills");
        UUID transport = findCategoryIdByName(token, "Transport");

        // A description logged before keeps its category, whatever its words.
        mockMvc.perform(post("/api/expenses")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"amountPaise\":30000,\"categoryId\":\"" + utilities + "\",\"description\":\"Dhobi\"}"))
                .andExpect(status().isCreated());

        read(token, "dhobi 300, uber 230 yesterday, haircut 150")
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.drafts.length()").value(3))
                .andExpect(jsonPath("$.drafts[0].amountPaise").value(30000))
                .andExpect(jsonPath("$.drafts[0].categoryId").value(utilities.toString()))
                // A known merchant.
                .andExpect(jsonPath("$.drafts[1].description").value("Uber"))
                .andExpect(jsonPath("$.drafts[1].categoryId").value(transport.toString()))
                .andExpect(jsonPath("$.drafts[1].type").value("NEED"))
                // Unknown and no AI here: the user picks.
                .andExpect(jsonPath("$.drafts[2].categoryId").value(Matchers.nullValue()))
                .andExpect(jsonPath("$.drafts[2].usedAi").value(false));

        read(token, "Rs.450.00 debited from A/c XX1234 to VPA zomato@hdfcbank. Ref no 635123456789")
                .andExpect(jsonPath("$.drafts[0].amountPaise").value(45000))
                .andExpect(jsonPath("$.drafts[0].description").value("Zomato"))
                .andExpect(jsonPath("$.drafts[0].categoryId").value(findCategoryIdByName(token, "Dining").toString()));

        read(token, "Rs.50,000.00 credited to A/c XX1234 by NEFT SALARY")
                .andExpect(jsonPath("$.drafts.length()").value(0))
                .andExpect(jsonPath("$.message").value(SmartAddService.CREDIT));
        read(token, "123456 is your OTP. Do not share it.")
                .andExpect(jsonPath("$.message").value(SmartAddService.NOT_A_PAYMENT));
        read(token, "lunch with the team")
                .andExpect(jsonPath("$.message").value(SmartAddService.UNREADABLE));
        read(token, " ").andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.message").value("Text is required"));
    }

    @Test
    void spokenAmountsThatMayHideAForOfferTheRoundAmountToo() throws Exception {
        String token = registerUserAndGetToken();
        onboardUser(token);

        // "I paid 250 for groceries", heard as "254 groceries": both amounts go back to choose from.
        mockMvc.perform(post("/api/smart-add/read")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(jsonMapper.writeValueAsString(
                                java.util.Map.of("text", "I paid 254 groceries", "spoken", true))))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.drafts[0].amountPaise").value(25400))
                .andExpect(jsonPath("$.drafts[0].alternativeAmountPaise").value(25000))
                .andExpect(jsonPath("$.drafts[0].description").value("Groceries"));
        // Typed, the same text is taken as written.
        read(token, "I paid 254 groceries")
                .andExpect(jsonPath("$.drafts[0].alternativeAmountPaise").value(org.hamcrest.Matchers.nullValue()));
    }

    private ResultActions read(String token, String text) throws Exception {
        return mockMvc.perform(post("/api/smart-add/read")
                .header(HttpHeaders.AUTHORIZATION, bearer(token))
                .contentType(MediaType.APPLICATION_JSON)
                .content(jsonMapper.writeValueAsString(java.util.Map.of("text", text))));
    }
}
