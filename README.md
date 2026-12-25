# BP Companion of Jaisung NOH

혈압(BP)을 기록하는 iOS 앱입니다. SwiftUI + SwiftData + Swift Charts, 오렌지 색상 테마, iCloud(CloudKit) 동기화.

![icon](BPCompanion/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png)

## 화면 구성

| 탭 | 내용 |
|---|---|
| **Home** | 제목 *BP companion of Jaisung NOH*. `LAST 10 READINGS` (SYSTOLIC / DIASTOLIC / HR / MAP 의 MAX·MIN·AVG), `YOUR LAST READINGS`. 우상단 **+** 로 입력 · **YOUR LAST WEIGH-IN**(최근 체중 측정: 체중과 직전 대비 변화, BMI·등급, 체지방률, 제지방량, 골격근·내장지방(가져온 기록이 있을 때), 날짜·출처) |
| **History** | 위쪽에서 **Blood Pressure / Weight** 전환. Weight = 건강 앱(YUNMAI)의 측정 기록을 월별로(체중·직전 대비 ▲▼, BMI·등급, 체지방률, 제지방량, 시간, 출처 앱; 읽기 전용). Blood Pressure = 월별 섹션(접기/펼치기), 날짜 아이콘, 수축기/이완기(단계별 색상), 맥박, MAP, 시간, 약 복용(💊) 표시. 연필 버튼 = 편집/삭제 모드, 행을 누르면 수정 |
| **Reports** | 위쪽 **Blood Pressure / Weight / Diet** 전환. Blood Pressure › Summary 에는 **아침(AM)·저녁(PM) 평균** 비교가 있습니다. **Diet** = 식사 일지 분석 4페이지: **Diet Summary**(기록 일수·식사 수·평균 칼로리·평균 배고픔·운동·기분 분포) · **Calories**(일별 칼로리 막대 + 평균선·목표선, 최고/최저/합계, 목표 이내 일수, 칼로리 막대와 체중 꺾은선을 겹친 그래프) · **Habits**(일별 평균 배고픔 꺾은선, 운동 시간 막대) · **Analysis**(식사 시간대별 횟수·칼로리, 야식·아침 거름·운동한 날 칼로리·체중 변화·자주 먹은 음식/장소 관찰). Blood Pressure = 좌우 스와이프로 4페이지: **Summary**(MAX/MIN/AVG 표) · **Trend**(BP/HR 꺾은선 + 평균 점선) · **Range**(구간별 횟수·비율) · **Statistics**(Max/Avg/Min 막대). 처음 열면 **2W(최근 2주)**, 상단 From/To 와 ‹ › 로 기간 이동, 하단 **D / 2W / M / Y / Custom**(2W = 오늘 포함 14일, ‹ › 로 2주씩 이동)(Custom은 휠로 날짜 선택 + **최근 2주 / 이번 달 / 올해** 빠른 선택), 오늘이 아닌 기간을 볼 때 **Today** 버튼으로 오늘로 복귀, **All / AM / PM** 필터, 📷 버튼 = 현재 페이지 이미지로 공유 |
| **Diet** | 종이 식사 일지를 앱으로: 날짜(‹ ›, Today) 바로 아래 **Add Meal** 로 식사마다 추가 — 시간·장소·음식 종류·용량·배고픔 정도(1–5). 표의 행을 누르면 수정·삭제. **사진**: 식사 입력 화면에서 카메라로 찍거나 사진을 골라 식사에 붙이면(작게 줄여 저장, iCloud 동기화·백업 포함) 기기 안에서 읽어 음식 종류(Apple Vision 분류)·포장 상표/제품명 글자(한글·영어 OCR)·바코드를 **눌러서 추가**할 칸으로 보여 줍니다. 바코드가 인식되면 제품명·브랜드·용량을 Open Food Facts에서 가져와 빈 칸에 채웁니다(바코드 번호만 전송). **AI 인식**(PlaceCards 앱과 같은 방식): Settings › AI Food Recognition 에서 Claude·ChatGPT·Gemini·Gateway 각각의 API 키와 모델을 저장(기기 Keychain, 백업에는 포함 안 됨)하고 ▲▼ 로 **우선순위**를 정하면, 사진 아래 **Analyze with AI** 가 위에서부터 차례로 시도하고 실패하면 다음 서비스로 넘어갑니다(어느 서비스가 답했는지 표시). 음식 이름·양·상표·대략의 칼로리를 알려 주고 빈 칸을 채웁니다. 답변 언어(한국어/English/日本語/中文) 선택. 버튼을 누를 때만, 처음 한 번 확인 후 사진을 해당 서비스로 전송. 그 아래 **기분상태**(Good/Fair/Bad/Very Bad), **운동**(종류·시간), **불편한 증상·문의사항** 메모, **WEIGHT GOAL**(표준체중 = (키−100)×0.9, 현재 체중과 10% 이상 차이 나면 첫 목표는 현재 체중의 10% 감량). iCloud 동기화·백업·CSV 내보내기 포함. **먹은 양(Portion eaten)**: 사진·음식의 일부만 먹었을 때 ¼ · ½ · ¾ · All 또는 5% 단위(5–300%)로 정하면, 칼로리·영양은 전체 기준으로 입력(AI 추정 포함)하고 **먹은 몫만 계산해 저장**합니다(수정 화면에서는 전체 기준으로 다시 보임, 목록엔 "50% eaten", CSV에 Portion eaten 열), **영양 정보(탄수화물·단백질·지방·나트륨, 선택 입력; AI가 추정)**, **음성 입력**(🎤, 말하면 Food 칸에 받아 적음; 한국어/English/日本語/中文) 과 **글로 쓴 설명에서 칼로리·영양 추정**(AI), **즐겨찾기 식사**(⭐ 저장·탭 한 번에 채움·길게 눌러 제거), **최근 먹은 음식**(탭 한 번에 음식·양·칼로리 채움), 같은 음식의 **지난번 칼로리 제안**, 식사를 길게 눌러 **오늘로 복사**, **하루 칼로리 목표**(남은/초과 kcal 표시, Reports 막대 그래프에 목표선). 식사 목록은 카드형 리스트(사진·시간·장소·음식·양·배고픔)이며, Settings › Data › **Export Diet by Date (CSV)** 에서 시작일·종료일을 정해 그 기간의 식사 기록만 CSV로 저장합니다. 식사마다 **칼로리(kcal)** 칸이 있고(AI가 추정해 채워 줌) 하루 합계가 표시되며, 목록의 🗑 버튼으로 식사를 바로 삭제할 수 있습니다 |
| **Settings** | 0. **Back Up All Data / Restore from Backup** (혈압·체성분·식사 일지 모든 자료를 **iCloud Drive › BPCompanion** 폴더(자동 생성, 파일 앱에서 보임)에 `BPCompanion_Backup_날짜_시간.json` 하나로 저장, 복원은 그 폴더의 백업 목록에서 선택 또는 다른 파일 선택 — 혈압 기록(메모·★ 포함), 윈마이 체성분 전체, 이름; 복원 시 중복 없이 합침) 1. **Export All Data (CSV)** (폴더 하나에 혈압 `BloodPressure_Data_날짜.csv` + 체성분 `Body_Data_날짜.csv` + 식사 일지 `Diet_Data_날짜.csv`) 2. **Import (CSV)** (아래 Info 는 평소 접힘, 가져오기/내보내기 후 결과와 함께 펼쳐짐) 3. **iCloud Sync** 4. **Apple Health** 쓰기, 이름 변경 |
| **Reports › Weight** | 좌우 스와이프로 5페이지: **Body Summary**(최근값·BMI 등급·신장 + 기간 MAX/MIN/AVG/변화) · **Weight Trend**(항목별 그래프·평균선) · **Composition**(골격근·수분·단백질·내장지방·골량·BMR·신체 나이·지방무게) · **Analysis**(변화 해석) · **Weigh-ins**(기간 내 측정 기록). 출처 앱 필터, AM/PM 구분 없음 |
| **+ Add Entry** | Basic(혈압/맥박 휠 ↔ 날짜·시간 휠, Drug 스위치. 새 기록은 최근 10분 이내 **Apple Watch 심박수**를 건강 앱에서 읽어 맥박에 자동 입력, ⌚ 버튼으로 다시 읽기, 휠을 돌리면 직접 입력) · Note(메모 + ★). 체중은 입력하지 않음 → Reports › Weight |

혈압 색상 기준: 수축기 <90 저혈압(파랑) · 90–119 정상(초록) · 120–139 주의(주황) · ≥140 고혈압(빨강) / 이완기 <60 · 60–79 · 80–89 · ≥90.
MAP = 이완기 + (수축기 − 이완기) / 3.

## 빌드 방법

요구사항: **Xcode 16 이상**, iOS/iPadOS 17 이상 **iPhone · iPad** (유니버설 앱). iPhone은 세로 고정, iPad는 모든 방향 회전과 Split View/Slide Over를 지원하며 표와 목록은 넓은 화면에서 가운데 정렬됩니다.

1. `BPCompanion.xcodeproj` 를 Xcode로 엽니다.
2. Target **BPCompanion › Signing & Capabilities** 에서 **Team** 을 선택합니다.
   필요하면 Bundle Identifier(`com.jaisungnoh.BPCompanion`)를 본인 것으로 바꿉니다.
3. iCloud 동기화를 쓰려면 같은 화면의 **iCloud** 항목에서 CloudKit 컨테이너
   `iCloud.com.jaisungnoh.BPCompanion` 를 체크(또는 + 로 생성)합니다. Bundle ID를 바꿨다면 컨테이너 이름도 `iCloud.<bundle id>` 로 맞춰 주세요.
   (Background Modes › Remote notifications, Push Notifications 는 이미 설정되어 있습니다.)
4. ▶︎ Run.

iCloud 설정이 없거나 iCloud에 로그인되어 있지 않으면 앱은 자동으로 기기 내 저장소만 사용합니다.
Settings 의 iCloud Sync 스위치 변경은 앱을 다시 실행해야 적용됩니다.

## Apple 건강(Health) 앱 연동

- **Settings › Apple Health › Write to Health** 를 켜면 권한을 요청한 뒤 기존 기록 전체를 건강 앱에 저장합니다.
  - 혈압(수축기/이완기)과 심박수를 기록 시각 그대로 저장합니다(체중은 쓰지 않음). (약 복용·메모는 건강 앱에 해당 항목이 없어 저장하지 않습니다.)
- 켜 둔 동안 새로 추가·수정·삭제·가져오기 한 기록은 건강 앱에도 자동 반영됩니다.
  다른 기기에서 iCloud로 넘어온 기록은 **Send All Readings to Health** 로 보낼 수 있습니다(중복되지 않음 — 기록마다 고유 동기화 ID 사용).
- **체성분 읽기 (YUNMAI 등)**: Settings › Apple Health › **Read Body Data** (기본 켜짐). YUNMAI 앱이 건강 앱에 넣은 체중·BMI·체지방률·제지방량·신장을 읽어 **Reports › Weight**에서 혈압과 따로 분석합니다. 혈압 기록에 체중을 붙이거나 앱에서 체중을 입력하지 않습니다.
  - YUNMAI 앱에서 건강 앱 연동을 켜야 합니다(Me › Connect to Health).
  - 앱이 열려 있는 동안 새 측정값이 들어오면 자동으로 다시 읽습니다. Home의 "YOUR LAST READINGS"에는 최근 체중이 함께 표시됩니다.
  - 예전 혈압 앱 **"BP"** 가 건강 앱에 넣은 체중(매 기록마다 같은 값)은 기본으로 제외합니다. Settings › Apple Health › **Body Data Sources** 에서 앱별로 켜고 끌 수 있습니다. 이 선택은 iCloud Sync가 켜져 있으면 iCloud 키-값 저장소로 iPhone·iPad에 같게 맞춰집니다. (다른 앱이 쓴 건강 자료는 iOS 제한으로 이 앱에서 지울 수 없음 — 지우려면 건강 앱 › 체중 › 데이터 소스 및 접근 › BP › 데이터 삭제)
- **윈마이 과거 기록 가져오기**: Settings › Data › **Import YUNMAI Data** 에서 iMazing으로 꺼낸 윈마이 앱 파일(`.imazingapp`)이나 그 CSV를 고르면, 윈마이 앱에 저장된 전체 측정 기록(체중, BMI, 체지방률, 제지방량, 골격근, 수분, 단백질, 내장지방, 골량, 기초대사량, 신체 나이, 신장)을 앱에 저장합니다.
  - 가져온 기록은 혈압 기록처럼 **iCloud로 다른 기기와 동기화**되어 건강 앱이 없는 iPad에서도 보입니다.
  - 같은 측정 시각(분)은 하나로 합치며, 다시 가져오면 새 측정만 추가하고 빈 항목만 채웁니다. 건강 앱에 같은 측정이 있으면 건강 앱 값을 씁니다.
  - 새 측정은 평소처럼 윈마이 → 건강 앱으로 자동으로 들어오고(체중·BMI·체지방률·제지방량·신장), 골격근 등 나머지 항목은 가끔 iMazing으로 다시 꺼내 가져오면 채워집니다.
  - Settings › Apple Health › **Send All to Health**: 혈압 기록과 함께 가져온 윈마이 기록 중 건강 앱에 없는 측정의 체중·BMI·체지방률·제지방량·신장을 원래 날짜로 씁니다(출처: BP Companion, 다시 눌러도 중복 없음). 보내기 전에 필요한 쓰기 권한을 모두 요청하고, 허용되지 않은 항목은 건너뛴 뒤 이름을 알려 줍니다. 골격근 등은 건강 앱에 항목이 없어 앱 안에서만 표시됩니다.
  - History › Weight 각 줄과 Reports › Weight **COMPOSITION** 표에 골격근·수분·단백질·내장지방·골량(%)·기초대사량·신체 나이·지방무게가 표시됩니다.
  - BMI 등급은 대한비만학회 기준(정상 18.5–22.9, 과체중 23–24.9, 비만 25 이상)입니다.
- 기본으로 켜져 있어 **iPhone/iPad에서 처음 실행할 때 건강 권한 창**이 뜹니다. 권한을 한 번 요청해야
  건강 앱 › 공유 › 앱 및 각 항목의 **데이터 소스**에 BP Companion 이 나타납니다.
- Settings › Apple Health › Health Access 에서 상태(Allowed / Not allowed / Not asked yet)와 오류를 볼 수 있습니다.
  "Missing com.apple.developer.healthkit entitlement" 오류가 보이면 Xcode › Signing & Capabilities 에 HealthKit 을 추가하고 다시 설치하세요.
- 건강 앱이 없는 Mac(Designed for iPad)에서는 이 항목이 보이지 않습니다.
- Xcode: Signing & Capabilities 에 **HealthKit** 이 표시되는지 확인하세요(entitlements 에 이미 포함). 없으면 + Capability › HealthKit 추가.

## iCloud 동기화

- 기록은 SwiftData + CloudKit 으로 사용자의 **개인(private) iCloud 데이터베이스**에 저장되어,
  같은 Apple ID로 로그인한 모든 iPhone/iPad에 자동으로 동기화됩니다. (서버 비용 없음, 다른 사람은 볼 수 없음)
- 이미 기기에 있던 기록은 동기화를 켜면 iCloud로 업로드됩니다.
- **Settings › iCloud** 에서 계정 상태, 동기화 상태(Syncing… / Up to date / 오류), 마지막 동기화 시각을 볼 수 있습니다.
  iCloud 기능이 설정되지 않은 빌드면 "iCloud unavailable – saved on this device"와 원인이 표시됩니다.

### 확인 순서
1. 위 빌드 방법 2–3단계(Team, iCloud 컨테이너 체크)를 완료합니다.
2. 두 기기(또는 기기 + 시뮬레이터)에 같은 Apple ID로 iCloud 로그인 후 앱을 설치합니다.
   시뮬레이터는 설정 앱에서 iCloud 로그인이 필요합니다.
3. 한 기기에서 기록을 추가하면 다른 기기에 보통 수십 초 안에 나타납니다. 안 보이면 앱을 백그라운드로 보냈다가 다시 열어 보세요.
4. 개발 중 데이터는 CloudKit **Development** 환경에 저장됩니다. TestFlight/App Store 배포 전에는
   [CloudKit Console](https://icloud.developer.apple.com) 에서 스키마를 **Deploy Schema Changes → Production** 해야 합니다.

## CSV 형식

기존 앱의 `BloodPressure_Data_YYYYMMDD.csv` 와 **같은 형식**으로 내보내고 가져옵니다.

```
"Date Time","Period","Systolic (mmHg)","Diastolic (mmHg)","MAP (mmHg)","Heart Rate (bpm)","Weight (kg)","Drug","Note"
"2026. 11. 19. 06:54","Morning","141","95","110","66","84.5","YES",""
"2026. 11. 18. 21:12","Evening","149","91","110","70","84.5","YES",""
```

- 모든 칸을 따옴표로 감싸고, 최신 기록이 맨 위, UTF-8, 파일 이름 `BloodPressure_Data_20261119.csv`
- Period: Morning 04:00–11:59 · Day 12:00–17:59 · Evening 18:00–03:59
- MAP = 이완기 + (수축기 − 이완기)/3 반올림, Drug = `YES`/`NO`. Weight 칸은 형식 호환을 위해 남겨 두며, 가져온 CSV의 체중 값을 그대로 보관했다가 내보낼 때 다시 씁니다(앱 화면에는 표시하지 않음)
- 가져오기: `Date Time`, `Systolic`, `Diastolic` 열은 필수. `Period`, `MAP` 은 다시 계산하므로 무시합니다.
  같은 시각(분)·같은 혈압·맥박의 기록은 중복으로 보고 건너뜁니다. 이전 형식(`date,systolic,...`)도 읽을 수 있습니다.
- ★(starred) 표시는 이 형식에 칸이 없어 내보내지 않습니다.

### 가져오는 방법
1. **Settings › Import (CSV)** 에서 파일 선택
2. 또는 Files·메일·카카오톡 등에서 `.csv` 파일을 탭/공유 → **BP Companion** 선택 → "Import" 확인
   (가져온 뒤 History 탭으로 이동). UTF-8, UTF-16, CP949(한글 Excel) 인코딩을 읽을 수 있습니다.

## 폴더 구조

```
BPCompanion/
  BPCompanionApp.swift      앱 진입점, SwiftData + CloudKit 컨테이너
  Models/Reading.swift      기록 모델, 혈압 단계
  Utilities/                Theme(오렌지 색상), Stats, CSV
  Views/                    Home, History, AddEntry, Settings, StatsTable
  Views/Reports/            Reports(기간·필터), Trend, Range, Statistics
  Assets.xcassets/          AppIcon(1024), AccentColor
Config/                     Info.plist(추가 키), entitlements(iCloud)
docs/                       원본 사양서(docx)와 참고 스크린샷
tools/make_icon.py          앱 아이콘 생성 스크립트 (Pillow)
```

## 건강 리포트 PDF · 테스트

- **Settings › Data › Export Health Report (PDF)**: 기간을 정하면 혈압(요약표·그래프)·체중(처음/마지막/변화·그래프)·식사(평균 칼로리·목표·배고픔·운동·증상 메모)를 A4 PDF로 만들고, 혈압 기록표와 일별 식사표를 뒤에 붙입니다. 공유·파일 저장·인쇄 가능.
- **AI 비용 안내**: Settings › AI Food Recognition 의 각 서비스에 사진 한 장당 대략의 비용을 표시합니다(추정치).
- **단위 테스트**: `BPCompanionTests/DietLogicTests.swift` (칼로리 합계, 목표 대비 남은 양, 최근 음식, 지난번 칼로리, 기간별 CSV). Xcode에서 File › New › Target… › Unit Testing Bundle 로 `BPCompanionTests` 타깃을 만들어 이 파일을 넣고 ⌘U 로 실행합니다.

## 안전장치

- 식사를 지우면 화면 아래에 **Undo** 가 8초간 나옵니다(목록·수정 화면 모두).
- **자동 안전 백업**(이 기기 내부, 최근 12개): 하루 한 번(앱 사용 시), 그리고 백업 복원·가져온 윈마이 데이터 삭제 **직전**. Settings › Restore from Backup › **Safety backups (this device)** 에서 되돌립니다.
- 혈압 분석(Reports › Diet › Analysis): 나트륨·칼로리가 많은 날과 적은 날의 평균 수축기 혈압 비교, 나트륨과 수축기 혈압의 상관계수(기록 7일 이상일 때). 내 기록 안의 연관성일 뿐 원인을 증명하지는 않습니다.

## 운동 칼로리 (건강 앱)

- Settings › Apple Health › **Read Exercise Calories**(기본 켜짐): 건강 앱의 **활동 에너지(운동으로 소모한 칼로리)** 와 **운동 시간**을 읽기 전용으로 가져옵니다(Apple Watch·iPhone 값, 중복 없이 하루 합계). 처음 Diet 탭을 열 때 건강 앱 권한 창이 한 번 뜹니다.
- Diet 탭 Exercise: 그날의 "○○ kcal burned · ○○ min exercise", "Eaten − burned = net", 운동 시간 칸이 비었으면 "Use ○○ min from Health" 버튼.
- Reports › Diet: Summary 타일(하루 평균 소모), Calories 페이지 **EATEN vs BURNED** 막대 그래프와 평균 순칼로리, Analysis 문장. History › Diet 행에 소모 칼로리, 건강 리포트 PDF 와 식사 CSV(`Active Energy from Health (kcal)` 열)에도 포함.
- 권한을 거부했거나 기록이 없으면 안내 문구만 나옵니다(읽기 권한은 앱이 거부 여부를 알 수 없습니다).

## 개수 곱하기 (Count)

- Diet › Add Meal 의 **Count**(× 1…99): 만두 3개, 조각 2개처럼 **한 개 기준**으로 칼로리·영양을 입력하면 개수만큼 곱해 저장합니다. 먹은 양(%)과 함께 쓰면 한 개 × 개수 × 비율로 계산합니다(예: 4개 중 절반 = ×4 × 50%).
- 입력 칸에는 항상 한 개 기준 값이 보이고(수정 화면도 동일), 목록에는 "× 3", CSV 에는 `Count` 열, 백업·iCloud 동기화에도 포함됩니다. 최근 음식·즐겨찾기·복사는 한 개 기준으로 불러옵니다.
- 저장 필드 `count`(선택값)가 추가됩니다. TestFlight 배포 시에는 CloudKit Production 스키마 배포가 필요합니다.

## 걸음 수·휴식 에너지·수분·달력·검색·사진 모아보기·위젯

- **건강 앱 확장**: 활동 에너지 외에 **걸음 수, 휴식 에너지(기초대사), 안정 시 심박**도 읽습니다(Settings › Apple Health › Read Exercise Calories 하나로 켜고 끔). 처음 한 번 권한 창이 다시 뜹니다. Diet 탭 Exercise 아래에 "걸음 수·안정 시 심박·휴식+활동=총 소모·순 칼로리"가 나오고, History › Diet 행, Reports › Diet(Burned 타일은 이제 **휴식+활동 총 소모**, Steps/Water 타일, 섭취 vs 소모 그래프, 걸음 7,000 보다 많은 날/물 1,500 ml 보다 많은 날의 평균 수축기 혈압 비교), 식사 CSV(`Resting Energy`, `Steps`, `Resting Heart Rate` 열)에 들어갑니다.
- **수분(Water)**: Diet 탭의 WATER — 한 번에 1컵(250 ml), 목표 2,000 ml 진행 막대. 저장 필드 `waterMl`(선택값)이 하루 기록에 추가되며 백업·CSV·History·Reports 에 포함됩니다.
- **측정 달력**: History › Blood Pressure 오른쪽 위 달력 버튼. 날마다 아침(정오 전)·저녁 점으로 측정/누락을 보여 주고 그 달의 완전/일부/누락 일수와 연속 측정일을 표시합니다(첫 기록 이전 날은 누락으로 세지 않음).
- **음식 검색**: History › Diet 의 검색창 — 음식·장소·양으로 찾고 "N meals match · 평균 kcal" 요약을 보여 줍니다.
- **사진 모아보기**: Diet 탭 왼쪽 위 버튼 — 식사 사진을 월별 격자로, 눌러서 해당 식사를 열어 수정.
- **홈 화면 위젯**: 앱이 App Group(`group.com.jaisungnoh.BPCompanion`)에 최신 혈압과 오늘 칼로리·수분 요약을 씁니다. 위젯 확장 타깃과 App Group 은 Xcode 에서 한 번 추가해야 합니다 — `BPCompanionWidget/README.md` 참고.
- **단위 테스트**: `BPCompanionTests/README.md` 의 3단계로 Xcode 에 연결.

## 윈마이 가져오기의 중복 방지

- 같은 파일을 다시 가져와도 **같은 측정은 다시 추가되지 않습니다**(같은 분, 또는 2분 이내이면서 체중이 0.2 kg 이내로 같으면 같은 측정). 결과 메시지에 "N already in the app (not added again)"로 건너뛴 개수가 나옵니다. 빈 항목만 채웁니다.
- 건강 앱에 같은 측정이 이미 있으면(±3분) 가져온 기록은 별도 줄로 나오지 않고 건강 앱 줄에 합쳐져 골격근·수분 등만 붙습니다. "Send All to Health" 도 건강 앱에 이미 있는 측정(±3분)은 다시 쓰지 않습니다.
- 두 기기에서 같은 파일을 가져와 iCloud 에서 중복이 생기면, 앱이 열릴 때와 가져올 때 자동으로 하나로 합칩니다.

## 혈압계 사진으로 읽기

- History/Home 의 **+ (Add Entry)** 화면의 **Read from monitor photo**: 사진을 찍거나 고르면 혈압계 화면의 숫자(수축기·이완기·맥박)를 **기기 안에서(Apple Vision 글자 인식)** 읽어 휠에 채웁니다. 날짜·시각(`12/24`, `08:41`)은 제외하고, 위에서 아래로 수축기 > 이완기(차이 10 이상) 쌍을 찾고 그 다음 숫자를 맥박으로 씁니다. 읽은 값은 항상 "혈압계와 맞는지 확인하고 Save" 문구와 함께 보여 줍니다.
- 못 읽거나 숫자가 의심되면 **Read with AI instead**: 설정해 둔 AI(Claude·ChatGPT·Gemini·Gateway)로 같은 사진을 보내 읽습니다. 버튼을 누를 때만, 처음 한 번 확인 후 전송(식사 사진과 같은 동의). AI 가 0 으로 답하거나 말이 안 되는 값은 버립니다.
- 사진은 저장하지 않습니다(읽은 뒤 버림).
