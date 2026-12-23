package com.byhadong.tday

import android.content.Context
import android.content.SharedPreferences

/**
 * Stage 1 & 2 native filter for Korean payment/banking notifications.
 *
 * Ensures personal chats (e.g. personal KakaoTalk) and promotional/reward
 * notifications are never queued or persisted on device.
 */
object TdayNotificationFilter {
    private const val PREFS_NAME = "tday_collector_prefs"
    private const val KEY_FINANCE_APPS = "filter_finance_apps_enabled"
    private const val KEY_SMS = "filter_sms_enabled"
    private const val KEY_KAKAO_ALIMTALK = "filter_kakao_alimtalk_enabled"

    data class FilterPrefs(
        val financeAppsEnabled: Boolean = true,
        val smsEnabled: Boolean = true,
        val kakaoAlimtalkEnabled: Boolean = true,
    )

    private val financePackageAllowlist = setOf(
        // Pay & Fintech
        "com.samsung.android.spay",
        "com.samsung.android.spayfw",
        "com.samsung.android.spaymini",
        "com.samsung.android.samsungpay.gear",
        "viva.republica.toss",
        "com.kakaopay.app",
        "com.nhn.android.search", // Naver (Naver Pay)
        "com.naverfin.payapp",
        "com.payco.app",
        "com.ssg.serviceapp.android.egiftcertificate",
        "com.lotte.lottemembers.lpoint",
        // Major Cards
        "com.shcard.smartpay",
        "com.shinhan.sbanking",
        "kr.co.samsungcard.mpocket",
        "com.hyundaicard.appcard",
        "com.kbcard.cxh.appcard",
        "com.kbstar.kbbank",
        "com.wooricard.smartapp",
        "com.wooribank.smart.npib",
        "com.hanaskcard.paycla",
        "com.kebhana.hanapush",
        "com.lcacApp", // Lotte Card
        "nh.smart.card",
        "nh.smart.banking",
        "com.bc.card",
        "kvp.jjy.MispAndroid320", // ISP/Paybooc
        // Major Banks & Internet Banks
        "com.kakaobank.channel",
        "com.kbankwith.smartbank",
        "com.ibk.android.ionebank",
        "com.epost.psf.sdsi",
        "com.suhyup.psmb",
        "kr.co.kfcc.mobilebank", // MG Saemaeul
        "com.cu.onbank", // Shinhyup
    )

    private val smsPackageAllowlist = setOf(
        "com.samsung.android.messaging",
        "com.google.android.apps.messaging",
        "com.android.mms",
        "com.skt.prod.dialer",
        "com.kt.olleh.message",
        "com.lguplus.message",
    )

    private const val KAKAO_TALK_PACKAGE = "com.kakao.talk"

    private val kakaoOfficialTitleKeywords = listOf(
        "알림톡", "페이", "월렛", "삼성월렛", "samsung wallet",
        "카드", "은행", "뱅크", "토스", "신한", "국민", "kb",
        "현대", "삼성", "우리", "하나", "롯데", "농협", "nh", "기업", "ibk",
        "카카오페이", "카카오뱅크", "네이버페이", "페이코", "비씨", "bc",
    )

    private val financialActionKeywords = listOf(
        "승인", "결제", "출금", "입금", "이체", "취소", "환불", "송금",
        "체크", "일시불", "할부", "자동이체", "사용", "청구",
    )

    private val noiseRejectKeywords = listOf(
        "광고", "이벤트", "혜택", "포인트 적립", "멤버십 적립", "캐시백", "할인쿠폰", "쿠폰",
        "출석체크", "룰렛", "당첨", "무료", "프로모션", "마케팅", "추천인",
        "명세서 도착", "명세서가 도착", "청구서 도착", "이용대금명세서",
        "한도 상향", "대출 한도", "신용점수", "만보기", "행운복권",
        "탑승권", "티켓", "디지털 키", "학생증",
    )

    private val amountRegex = Regex(
        """(?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]{2,})\s*원|(?:₩|￦)\s*(?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]{2,})""",
    )

    fun loadPrefs(context: Context): FilterPrefs {
        val prefs: SharedPreferences =
            context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return FilterPrefs(
            financeAppsEnabled = prefs.getBoolean(KEY_FINANCE_APPS, true),
            smsEnabled = prefs.getBoolean(KEY_SMS, true),
            kakaoAlimtalkEnabled = prefs.getBoolean(KEY_KAKAO_ALIMTALK, true),
        )
    }

    fun savePrefs(context: Context, prefs: FilterPrefs) {
        context.applicationContext
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_FINANCE_APPS, prefs.financeAppsEnabled)
            .putBoolean(KEY_SMS, prefs.smsEnabled)
            .putBoolean(KEY_KAKAO_ALIMTALK, prefs.kakaoAlimtalkEnabled)
            .apply()
    }

    fun shouldCapture(
        context: Context,
        packageName: String,
        title: String,
        text: String,
    ): Boolean {
        val prefs = loadPrefs(context)
        val pkg = packageName.trim()
        val combined = "$title $text"
        val lowerCombined = combined.lowercase()
        val lowerTitle = title.lowercase()

        // Stage 2: noise rejection & must contain a KRW amount.
        if (noiseRejectKeywords.any { lowerCombined.contains(it) }) {
            return false
        }
        if (!amountRegex.containsMatchIn(combined)) {
            return false
        }

        val isDedicatedFinanceApp =
            pkg != "com.nhn.android.search" &&
                (financePackageAllowlist.contains(pkg) ||
                    pkg.contains("pay") ||
                    pkg.contains("card") ||
                    pkg.contains("bank"))
        if (isDedicatedFinanceApp) {
            return prefs.financeAppsEnabled
        }

        if (!financialActionKeywords.any { combined.contains(it) }) {
            return false
        }

        // Stage 1A: General portal finance app (e.g. Naver Pay inside Naver app).
        if (financePackageAllowlist.contains(pkg)) {
            return prefs.financeAppsEnabled
        }

        // Stage 1B: SMS / MMS financial messages only.
        if (smsPackageAllowlist.contains(pkg)) {
            if (!prefs.smsEnabled) return false
            val hasWebSender = combined.contains("[Web발신]") || combined.contains("Web발신")
            val hasCardOrBankCue = kakaoOfficialTitleKeywords.any { lowerCombined.contains(it) }
            return hasWebSender || hasCardOrBankCue
        }

        // Stage 1C: KakaoTalk official financial AlimTalk ONLY (block personal chats).
        if (pkg == KAKAO_TALK_PACKAGE) {
            if (!prefs.kakaoAlimtalkEnabled) return false
            val isOfficialTitle = kakaoOfficialTitleKeywords.any { lowerTitle.contains(it) }
            val hasAlimtalkStructure =
                text.contains("[Web발신]") ||
                    text.contains("승인") ||
                    text.contains("결제") ||
                    text.contains("입금") ||
                    text.contains("출금") ||
                    text.contains("잔액")
            return isOfficialTitle && hasAlimtalkStructure
        }

        return false
    }
}
