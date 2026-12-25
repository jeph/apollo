package io.jeph.apollo.assistant

/** What the button beside the bubble offers while it is open. */
internal class OpenOffer {
    private var sharing: SharingLook? = null
    private var offer: SharingOffer? = null

    fun open(offer: SharingOffer) {
        this.offer = offer
    }

    fun close() {
        offer = null
    }

    /** A question of Hermes closes it for good. A new problem opens it, after such a question. */
    fun follow(sharing: SharingLook?, isHermesAsking: Boolean): SharingOffer? {
        if (isHermesAsking) {
            close()
        } else if (sharing != this.sharing) {
            this.sharing = sharing
            offer = sharing?.problem?.offer()
        }
        return offer
    }
}
