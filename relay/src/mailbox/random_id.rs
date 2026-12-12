use uuid::Uuid;

use crate::mailbox::domain::SessionId;
use crate::mailbox::domain::SessionIdGenerator;

#[derive(Debug, Default, Clone, Copy)]
pub struct RandomSessionIdGenerator;

impl SessionIdGenerator for RandomSessionIdGenerator {
    fn generate(&self) -> SessionId {
        SessionId::from_entropy_bytes(Uuid::new_v4().as_bytes())
    }
}

#[cfg(test)]
mod random_session_id_generator {
    use super::RandomSessionIdGenerator;
    use crate::mailbox::domain::SessionIdGenerator;

    #[test]
    fn should_generate_distinct_32_character_hex_session_ids() {
        let generator = RandomSessionIdGenerator;

        let first = generator.generate();
        let second = generator.generate();

        assert_eq!(first.as_str().len(), 32);
        assert_eq!(second.as_str().len(), 32);
        assert_ne!(first, second);
        assert!(
            first
                .as_str()
                .bytes()
                .all(|byte| matches!(byte, b'0'..=b'9' | b'a'..=b'f')),
            "expected lowercase hex characters, got '{}'",
            first.as_str()
        );
    }
}
