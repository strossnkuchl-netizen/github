import { describe, expect, it } from "vitest";
import { addDays, isoWeekday, mondayOf, romeDate, romeTime, romeToIso } from "./time";

describe("Zeit-Hilfsfunktionen für Europe/Rome", () => {
  it("verwendet +01:00 im Winter und +02:00 im Sommer", () => {
    expect(romeToIso("2026-12-03", "20:30")).toBe("2026-12-03T20:30:00+01:00");
    expect(romeToIso("2026-07-15", "20:30")).toBe("2026-07-15T20:30:00+02:00");
  });
  it("behandelt die Tage der Zeitumstellung", () => {
    expect(romeToIso("2026-03-29", "01:30")).toBe("2026-03-29T01:30:00+01:00");
    expect(romeToIso("2026-03-29", "12:00")).toBe("2026-03-29T12:00:00+02:00");
    expect(romeToIso("2026-10-25", "12:00")).toBe("2026-10-25T12:00:00+01:00");
  });
  it("Hin- und Rückumwandlung", () => {
    const iso = romeToIso("2026-12-31", "23:45");
    expect(romeDate(iso)).toBe("2026-12-31");
    expect(romeTime(iso)).toBe("23:45");
  });
  it("eine nach Mitternacht endende Nachtschicht fällt auf den nächsten Kalendertag", () => {
    expect(romeDate("2026-12-09T01:30:00Z")).toBe("2026-12-09");
    expect(romeDate("2026-12-08T23:30:00Z")).toBe("2026-12-09");
  });
  it("berechnet Wochen", () => {
    expect(isoWeekday("2026-12-07")).toBe(1);
    expect(isoWeekday("2026-12-13")).toBe(7);
    expect(mondayOf("2026-12-10")).toBe("2026-12-07");
    expect(mondayOf("2026-12-07")).toBe("2026-12-07");
    expect(addDays("2026-12-28", 7)).toBe("2027-01-04");
  });
});
