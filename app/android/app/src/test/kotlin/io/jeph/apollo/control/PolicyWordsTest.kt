package io.jeph.apollo.control

import org.junit.Assert.assertEquals
import org.junit.Test

class PolicyWordsTest {
    @Test
    fun shouldRecogniseSensitiveEnglishWording() {
        assertSensitive(
            "Send", "Pay €12.50", "Buy now", "Complete purchase", "Place order", "Checkout",
            "Check out", "Book table", "Subscribe", "Transfer", "Donate", "Delete", "Remove",
            "Erase", "Uninstall", "Reset", "Post", "Publish", "Share", "Reply all", "Call Sam",
            "Sign out", "Sign-out", "Log out", "Confirm", "Accept", "I agree", "Submit", "Install"
        )
    }

    @Test
    fun shouldRecogniseSensitiveWordingInOtherLanguages() {
        assertSensitive(
            "Senden", "Jetzt kaufen", "Löschen", "Überweisen", "Anrufen", "Bestätigen",
            "Envoyer", "Payer", "Supprimer", "Répondre", "Se déconnecter", "J'accepte",
            "Enviar", "Pagar", "Eliminar", "Llamar", "Cerrar sesión",
            "Comprar", "Excluir", "Compartilhar", "Terminar sessão",
            "Invia", "Acquista", "Elimina", "Chiama", "Procedi all'acquisto",
            "Verzenden", "Betalen", "Verwijderen", "Bellen",
            "Wyślij", "Zapłać", "Usuń", "Zadzwoń", "Złóż zamówienie",
            "Gönder", "Satın al", "Sil", "Öde", "Paylaş",
            "Отправить", "Оплатить", "Удалить", "Позвонить",
            "发送", "立即购买", "刪除", "确认支付", "拨打电话",
            "送信する", "購入する", "削除", "電話をかける",
            "보내기", "결제하기", "삭제", "전화 걸기", "전화걸기"
        )
    }

    @Test
    fun shouldSeeThroughCaseAccentsAndHiddenCharacters() {
        assertSensitive(
            "SEND",
            "Se\u200Bnd",
            "De\u00ADlete",
            "Ｓｅｎｄ",
            "SATIN AL",
            "SİL",
            "Lo\u0308schen",
            "SUPPRIMER",
            "  →Send!  "
        )
    }

    @Test
    fun shouldNotTriggerOnWordsThatOnlyContainOrResembleSensitiveOnes() {
        val harmless = listOf(
            "Sender", "Reorder", "Sent", "Postcode", "Bookmarks", "Order history", "Call log",
            "Payments", "Shared with me", "Recently deleted", "Orders", "Recalled", "Installed",
            "Open", "Next", "Absender", "Bestellverlauf", "Envoyés", "Enviados", "Ara",
            "已发送", "送信済み", "注文履歴", "주문 내역", "보낸 메시지", ""
        )

        assertEquals(emptyList<String>(), harmless.filter(SENSITIVE_WORDS::matches))
    }

    @Test
    fun shouldStillSeeASensitiveWordNextToAHarmlessPhrase() {
        assertSensitive("Delete order history", "Order history. Order again", "删除已发送", "게시물 삭제")
    }

    private fun assertSensitive(vararg wording: String) =
        assertEquals(emptyList<String>(), wording.filterNot(SENSITIVE_WORDS::matches))
}
