package com.financetracker;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.Clock;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;

import tools.jackson.databind.JsonNode;

class ExpenseImportIntegrationTest extends AbstractIntegrationTest {

    @Autowired
    private Clock clock;

    @Test
    void previewGuessesCategoriesAndMarksRowsAlreadyLogged() throws Exception {
        String token = registerUserAndGetToken();
        onboardUser(token);
        LocalDate today = LocalDate.now(clock);
        LocalDate earlier = today.minusDays(2);
        String groceries = findCategoryIdByName(token, "Groceries").toString();
        // Their own history: "Corner shop" was groceries.
        send(token, "/api/expenses/import", Map.of("rows", List.of(Map.of("date", earlier.toString(),
                "description", "Corner shop", "amountPaise", 25_000, "categoryId", groceries))), 200);

        JsonNode preview = send(token, "/api/expenses/import/preview", Map.of("rows", List.of(
                line(today, "UPI/DR/4411/ZOMATO/Payment", 45_000),
                line(today, "  Corner   shop ", 9_900),
                line(earlier, "Corner shop", 25_000),
                line(today, "NEFT to Ramesh", 100_000),
                line(today, "UPI/DR/4411/ZOMATO/Payment", 45_000))), 200).get("rows");
        assertEquals(5, preview.size());
        assertEquals(findCategoryIdByName(token, "Dining").toString(), preview.get(0).get("categoryId").asText());
        assertEquals("WANT", preview.get(0).get("type").asText());
        assertFalse(preview.get(0).get("duplicate").asBoolean());
        // Spaces tidied, and the person's own category wins.
        assertEquals("Corner shop", preview.get(1).get("description").asText());
        assertEquals(groceries, preview.get(1).get("categoryId").asText());
        // Logged already, and the same line twice in one file.
        assertTrue(preview.get(2).get("duplicate").asBoolean());
        assertTrue(preview.get(4).get("duplicate").asBoolean());
        assertTrue(preview.get(3).get("categoryId").isNull());
    }

    @Test
    void importSavesTheRowsSkipsWhatIsLoggedAndIsAllOrNothing() throws Exception {
        String token = registerUserAndGetToken();
        onboardUser(token);
        LocalDate today = LocalDate.now(clock);
        String dining = findCategoryIdByName(token, "Dining").toString();
        String other = findCategoryIdByName(token, "Other").toString();

        JsonNode first = send(token, "/api/expenses/import", Map.of("rows", List.of(
                row(today, "Swiggy", 30_000, dining, null),
                row(today.minusDays(1), "Gift", 50_000, other, "WANT"))), 200);
        assertEquals(2, first.get("added").asInt());
        assertEquals(0, first.get("skipped").asInt());

        // The same file again: nothing new.
        JsonNode again = send(token, "/api/expenses/import", Map.of("rows", List.of(
                row(today, "Swiggy", 30_000, dining, null))), 200);
        assertEquals(0, again.get("added").asInt());
        assertEquals(1, again.get("skipped").asInt());

        // A bad row (a future date) stops the whole file.
        send(token, "/api/expenses/import", Map.of("rows", List.of(
                row(today, "Chai", 2_000, dining, null),
                row(today.plusDays(3), "Later", 2_000, dining, null))), 400);
        JsonNode list = jsonMapper.readTree(mockMvc.perform(get("/api/expenses")
                        .header(HttpHeaders.AUTHORIZATION, bearer(token)))
                .andExpect(status().isOk())
                .andReturn().getResponse().getContentAsString());
        assertEquals(2, list.get("items").size());

        send(token, "/api/expenses/import", Map.of("rows", List.of()), 400);

        // Two identical rows in one file, both ticked: both go in (two teas the same day).
        JsonNode teas = send(token, "/api/expenses/import", Map.of("rows", List.of(
                row(today.minusDays(5), "Tea", 2_000, dining, null),
                row(today.minusDays(5), "Tea", 2_000, dining, null))), 200);
        assertEquals(2, teas.get("added").asInt());
    }

    private static Map<String, Object> line(LocalDate date, String description, long amountPaise) {
        return Map.of("date", date.toString(), "description", description, "amountPaise", amountPaise);
    }

    private static Map<String, Object> row(LocalDate date, String description, long amountPaise, String categoryId,
            String type) {
        return type == null
                ? Map.of("date", date.toString(), "description", description, "amountPaise", amountPaise,
                        "categoryId", categoryId)
                : Map.of("date", date.toString(), "description", description, "amountPaise", amountPaise,
                        "categoryId", categoryId, "type", type);
    }

    private JsonNode send(String token, String path, Object body, int expected) throws Exception {
        String response = mockMvc.perform(post(path)
                        .header(HttpHeaders.AUTHORIZATION, bearer(token))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(jsonMapper.writeValueAsString(body)))
                .andExpect(status().is(expected))
                .andReturn().getResponse().getContentAsString();
        return response.isBlank() ? null : jsonMapper.readTree(response);
    }
}
