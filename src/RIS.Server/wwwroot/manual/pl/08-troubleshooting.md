# Rozwiązywanie problemów

## Gdzie szukać przyczyny

1. **Szczegóły uruchomienia** – podsumowanie z kodem błędu, metryki (Execution Id) i log przebiegu.
2. **Folder błędów** zadania – obok pliku leży raport `.Status` z komunikatem D365 i pełną odpowiedzią.
3. **Log zadania** – `%ProgramData%\RIS5\logs\jobs\<Grupa.Zadanie>\`.
4. **D365** – *Zarządzanie danymi → Historia zadań* (wyszukaj po Execution Id); dla zadań cyklicznych *Zarządzaj zadaniami cyklicznymi*.

## Typowe sytuacje

| Objaw | Przyczyna i rozwiązanie |
|---|---|
| `RIS-AUTH-001` … `AADSTS7000215: Invalid client secret` | Wklejono *Secret ID* zamiast **wartości** sekretu albo sekret wygasł. Utwórz nowy sekret, wklej kolumnę *Value* w rejestracji aplikacji (*Rejestracje aplikacji*) i użyj **Testuj**. |
| Po imporcie z 4.x instancje D365 zgłaszają `AADSTS7000215` | RIS 4.x zapisywał sekret w każdym zadaniu osobno; wersje do 5.0.0-local.22 brały sekret z pierwszego zadania, a ten mógł być stary (sekret odnowiony tylko w części zadań). Na serwerze 4.x uruchom jako administrator: `"C:\Program Files\RIS5\cli\ris.exe" db import-4x "C:\Program Files (x86)\Recurring Integrations Scheduler\Schedule.xml" --secrets-only` – sprawdza w Entra ID sekrety rejestracji aplikacji klienta 4.x (`portable.config`) i wszystkich zadań, ustawia działający w rejestracji aplikacji (o tej samej nazwie albo tym samym client id); zadań nie zmienia. Jeśli raport mówi, że żaden nie został przyjęty, sekret wygasł – utwórz nowy. |
| `RIS-AUTH-001` … `AADSTS700016: Application … was not found` | Zły client id albo tenant w rejestracji aplikacji. |
| `RIS-HTTP-001` 401/403 przy wywołaniu D365 | Aplikacji nie dodano w D365 (*Aplikacje Microsoft Entra ID*) albo jej użytkownik nie ma uprawnień do zarządzania danymi lub firmy. |
| `RIS-IMP-001` … *exists and overwrite has not been specified* | Projekt danych istnieje w D365 – włącz **Nadpisz projekt danych** w zadaniu. |
| Po imporcie RIS zadanie cykliczne D365 wczytuje dane do złych pól | Import z nadpisaniem zmienił mapowanie projektu. Użyj osobnych projektów danych dla RIS i dla zadań cyklicznych; mapowanie przywróci import pliku z pełnym zestawem kolumn. |
| `RIS-IMP-004` | Pliki pakietu nie pasują do encji projektu – komunikat wymienia brakujące encje i nieznane pliki. Nazwij pliki jak encje. |
| `RIS-IMP-002` … *does not exist in D365* | Import do wielu firm: kod firmy z nazwy pliku lub folderu nie istnieje w D365. Popraw nazwę pliku/folderu i przenieś plik z folderu błędów z powrotem do folderu wejściowego. |
| `RIS-IMP-003` | Projekt danych nie istnieje (sprawdź dokładną nazwę) albo nie ma włączonych encji. |
| `RIS-EXP-001` | Eksport nie zakończył się w limicie czasu (domyślnie 12 h). Sprawdź wykonanie w D365 po Execution Id i obciążenie serwera wsadowego. |
| `RIS-HTTP-002` (503, 504, DNS) | Chwilowa niedostępność D365 (okno serwisowe) albo problem sieci/DNS serwera. Zwykle mija sam; powtarzające się błędy DNS zgłoś administratorom sieci. |
| `RIS-SFTP-001` | Serwer SFTP niedostępny, złe dane logowania albo folder zdalny. Użyj **Testuj połączenie** w *Serwerach SFTP*. |
| `RIS-CFG-003` / *Sprawdź dostęp* nie przechodzi dla `\\serwer\…` | Konto usługi nie ma dostępu do udziału – konta wbudowane (LocalService) nie mają dostępu sieciowego. Użyj konta domenowego lub gMSA. |
| `RIS-CFG-001` przy starcie, „klucz nie do odczytania” | Brak lub inne `keys\` (np. po przeniesieniu bazy na inny serwer) – ustaw sekrety ponownie. |
| Strona „Brak dostępu” | Twoje konto nie ma roli. Admin dodaje je (lub jego grupę) na stronie *Dostęp*; gdy nikt nie ma roli Admin – `ris access add Admin "DOMENA\konto"` na serwerze. Po dodaniu do nowej grupy AD wyloguj się z Windows i zaloguj ponownie. Na samym serwerze grupa Administratorzy nie wystarcza (UAC). |
| Przeglądarka pyta o login i hasło | Przeglądarka nie wysyła konta Windows pod ten adres – zobacz [Przeglądarka pyta o login i hasło](#signin-prompt). |
| Okno „Utracono połączenie z serwerem RIS” | Usługa była restartowana (np. aktualizacja). Strona przeładuje się sama po starcie usługi. |
| Instalator: „Certificate not found in LocalMachine\My” | Odcisk wpisany ze spacjami lub z innego magazynu – certyfikat musi być w *Komputer lokalny → Osobisty* i mieć klucz prywatny. |
| Wpisy dziennika zdarzeń są w logu *Application* | Po aktualizacji Windows przenosi źródło do logu RIS5 dopiero po restarcie komputera. |
| Instalator z PowerShella: `ParserError` przy `/VERYSILENT` | Dwa polecenia wklejone w jednej linii; uruchom je osobno. |

## Przeglądarka pyta o login i hasło {#signin-prompt}

RIS loguje kontem Windows, ale to **przeglądarka** decyduje, czy wyśle je sama, czy pokaże okno logowania. Edge i Chrome wysyłają konto bez pytania tylko pod adresy ze strefy *Intranet lokalny*: `localhost` i krótkie nazwy (`http://serwer`). Pełna nazwa z kropkami (`https://serwer.domena.local`) albo adres IP kończy się oknem logowania. Wpisanie `DOMENA\login` i hasła działa, ale można to ustawić na stałe.

**Najpierw sprawdź, czy to przeglądarka.** Na komputerze z przeglądarką, w wierszu poleceń (adres jak w przeglądarce):

```
powershell -NoProfile -Command "try { (Invoke-WebRequest http://localhost:5080/api/v1/jobs -UseDefaultCredentials -UseBasicParsing).StatusCode } catch { $_.Exception.Response.StatusCode.value__ }"
```

- `200` lub `403` – logowanie Windows działa (403 = konto bez roli w RIS), winne są ustawienia przeglądarki – czytaj dalej.
- `401` – Windows nie loguje się do usługi: konto lokalne zamiast domenowego, komputer spoza domeny albo zablokowany NTLM (przy `localhost` Kerberos nie działa, potrzebny jest NTLM).

**Zasada `AuthServerAllowlist`.** Sprawdź, czy jest ustawiona:

```
reg query "HKLM\SOFTWARE\Policies\Microsoft\Edge" /v AuthServerAllowlist
```

Ta zasada **zastępuje** regułę strefy Intranet: gdy jest ustawiona (przez GPO albo ręcznie), przeglądarka loguje automatycznie *tylko* pod adresy z listy – także `localhost` musi na niej być. Ustaw pełną listę adresów RIS, oddzielonych przecinkami (wiersz poleceń jako administrator):

```
reg add "HKLM\SOFTWARE\Policies\Microsoft\Edge" /v AuthServerAllowlist /t REG_SZ /d "localhost,serwer.domena.local" /f
```

Albo usuń błędny wpis, by wrócić do reguły strefy Intranet: `reg delete "HKLM\SOFTWARE\Policies\Microsoft\Edge" /v AuthServerAllowlist /f`.

Potem zamknij **wszystkie** okna przeglądarki (także działającej w tle), otwórz `edge://policy`, kliknij *Załaduj ponownie zasady* i sprawdź wartość. Chrome ma tę samą zasadę w `HKLM\SOFTWARE\Policies\Google\Chrome`.

- Wpis w `HKLM` działa dla **wszystkich użytkowników** tego komputera; wpis w `HKCU` – tylko dla bieżącego użytkownika.
- Jeśli zasada pochodzi z GPO domeny, ręczna zmiana zostanie nadpisana przy następnym odświeżeniu zasad – poproś administratorów AD o dopisanie adresu RIS w GPO (*Microsoft Edge → Uwierzytelnianie HTTP*).
- Bez zasad: dodaj adres w *Opcje internetowe* (`inetcpl.cpl`) → *Zabezpieczenia → Intranet lokalny → Witryny → Zaawansowane*. Na Windows Server włączona *Konfiguracja zwiększonych zabezpieczeń IE* zmienia strefy – zasada `AuthServerAllowlist` działa niezależnie od niej.
- Firefox: w `about:config` wpisz adres w `network.negotiate-auth.trusted-uris` i `network.automatic-ntlm-auth.trusted-uris`.

## Kody błędów

Każdy błąd zaczyna się od kodu, np. `[RIS-EXP-001]`. Ten sam kod jest w podsumowaniu uruchomienia, w logu i (jako identyfikator) w dzienniku zdarzeń.

| Kod | Znaczenie | Co zrobić |
|---|---|---|
| RIS-CFG-001 | Nieprawidłowa konfiguracja | Komunikat wymienia błędne ustawienia (`ris validate`). |
| RIS-CFG-002 | Zadanie wskazuje nieistniejącą instancję D365 | Dodaj instancję albo popraw zadanie. |
| RIS-CFG-003 | Folder nie istnieje albo brak dostępu | Sprawdź ścieżkę i uprawnienia konta usługi. |
| RIS-CFG-004 | Brak lub nieprawidłowy szablon pakietu | Sprawdź ścieżkę szablonu; wyeksportuj nowy szablon z D365 albo użyj koperty generowanej. |
| RIS-AUTH-001 | Logowanie do Entra ID nie powiodło się | Tenant, client id, sekret/certyfikat (ważność); kod AADSTS w komunikacie. |
| RIS-HTTP-001 | D365 odrzucił żądanie (4xx) | Powód z D365 jest w komunikacie (projekt, uprawnienia, firma). |
| RIS-HTTP-002 | Problem chwilowy (5xx, timeout, sieć) | Zwykle mija; przy powtórzeniach sprawdź sieć/DNS. |
| RIS-HTTP-003 | Nieoczekiwana odpowiedź D365 | Odpowiedź jest w logu; zgłoś, jeśli się powtarza. |
| RIS-EXP-001…004 | Eksport: limit czasu / błąd w D365 / brak pakietu / pobieranie | Sprawdź wykonanie w D365 po Execution Id; dla 004 – dostęp do Azure Blob. |
| RIS-IMP-001…004 | Import: żądanie odrzucone / brak firmy / brak projektu / pliki nie pasują do encji | Patrz tabela wyżej. |
| RIS-UPL-001 | Wysyłka do kolejki nie powiodła się | Raport błędu leży obok pliku w folderze błędów. |
| RIS-DWN-001/002 | Pobieranie / potwierdzenie nie powiodło się | Sprawdź zadanie cykliczne (activity ID) w D365; komunikat wróci do kolejki. |
| RIS-MON-001/002 | Import/przetwarzanie nie zakończyło się w czasie / zakończyło się błędami | Plik w *ProcessingErrors* z kluczami błędów i linkiem `.url` do D365. |
| RIS-MON-003 | D365 nie zna wykonania z pliku statusu (wyczyszczona historia, odświeżone środowisko, plik pozostały po 4.x lub z innego środowiska) | Plik raz trafia do *ProcessingErrors* i nie jest sprawdzany ponownie; zaimportuj go jeszcze raz, jeśli jest potrzebny. |
| RIS-FS-001/002 | Plik zablokowany / błąd operacji na pliku | Zablokowany plik czeka na następne uruchomienie. |
| RIS-SFTP-001 | Błąd SFTP | Serwer, dane logowania, folder zdalny. |
| RIS-GEN-001/002 | Błąd nieoczekiwany / nieznany status D365 | Szczegóły w logu – zgłoś. |
